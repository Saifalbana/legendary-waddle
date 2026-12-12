-- LUMORA: protected chat, gifts and game-session transactions.
-- Apply after the foundation and room-security migrations.

-- Remove broad client updates that could alter ownership or lifecycle fields.
revoke update on public.rooms from authenticated;
grant update(title,description,max_seats,is_private) on public.rooms to authenticated;

revoke update on public.game_sessions from authenticated;
revoke insert, update, delete on public.game_players from authenticated;
revoke insert, update, delete on public.gift_transfers from authenticated;
revoke insert, update, delete on public.wallets from authenticated;
revoke insert, update, delete on public.wallet_transactions from authenticated;
revoke insert, update, delete on public.inventory_items from authenticated;
revoke insert, update, delete on public.memberships from authenticated;
revoke insert, update, delete on public.user_roles from authenticated;
revoke insert, update, delete on public.audit_logs from authenticated;
revoke insert, update, delete on public.agency_members from authenticated;
revoke update, delete on public.agencies from authenticated;

-- Private conversations are created atomically with both participants.
create or replace function public.create_direct_conversation(p_other_user uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_other_user is null or p_other_user=auth.uid() then raise exception 'invalid participant'; end if;
  if not exists(select 1 from public.profiles where id=p_other_user) then raise exception 'user not found'; end if;

  select c.id into conversation_id
  from public.conversations c
  join public.conversation_members a on a.conversation_id=c.id and a.user_id=auth.uid()
  join public.conversation_members b on b.conversation_id=c.id and b.user_id=p_other_user
  where (select count(*) from public.conversation_members x where x.conversation_id=c.id)=2
  limit 1;
  if conversation_id is not null then return conversation_id; end if;

  insert into public.conversations(is_group,created_by) values(false,auth.uid()) returning id into conversation_id;
  insert into public.conversation_members(conversation_id,user_id)
  values(conversation_id,auth.uid()),(conversation_id,p_other_user);
  return conversation_id;
end;
$$;
revoke all on function public.create_direct_conversation(uuid) from public,anon;
grant execute on function public.create_direct_conversation(uuid) to authenticated;

-- Users may only create their own messages; conversation membership is checked by RLS.
revoke insert, update, delete on public.messages from authenticated;
grant insert(conversation_id,sender_id,kind,body,media_path) on public.messages to authenticated;

alter table public.gift_transfers add column if not exists idempotency_key text unique;

-- Gift sending is a single atomic paid-coins transaction. The client cannot set price.
create or replace function public.send_gift(
  p_recipient_id uuid,
  p_gift_id uuid,
  p_quantity integer default 1,
  p_idempotency_key text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare gift_row public.gifts%rowtype;
declare total_cost bigint;
declare new_balance bigint;
declare transfer_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_recipient_id is null or p_recipient_id=auth.uid() then raise exception 'invalid recipient'; end if;
  if p_quantity is null or p_quantity<1 or p_quantity>100 then raise exception 'invalid quantity'; end if;\n  if p_idempotency_key is not null and char_length(p_idempotency_key)>128 then raise exception 'invalid idempotency key'; end if;
  if p_idempotency_key is not null then
    select id into transfer_id from public.gift_transfers where idempotency_key=p_idempotency_key and sender_id=auth.uid();
    if transfer_id is not null then return transfer_id; end if;
  end if;

  select * into gift_row from public.gifts where id=p_gift_id and is_active for share;
  if not found then raise exception 'gift unavailable'; end if;
  if not exists(select 1 from public.profiles where id=p_recipient_id) then raise exception 'recipient not found'; end if;
  total_cost := gift_row.coin_price*p_quantity;

  update public.wallets
  set balance=balance-total_cost,updated_at=now()
  where user_id=auth.uid() and kind='paid_coins' and balance>=total_cost
  returning balance into new_balance;
  if not found then raise exception 'insufficient paid coins'; end if;

  insert into public.gift_transfers(sender_id,recipient_id,gift_id,quantity,total_paid,idempotency_key)
  values(auth.uid(),p_recipient_id,p_gift_id,p_quantity,total_cost,p_idempotency_key)
  returning id into transfer_id;

  insert into public.wallet_transactions(user_id,kind,amount,balance_after,reason,reference_id,idempotency_key)
  values(auth.uid(),'paid_coins',-total_cost,new_balance,'gift_sent',transfer_id::text,p_idempotency_key);
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values(auth.uid(),'gift.sent','gift_transfer',transfer_id::text,jsonb_build_object('gift_id',p_gift_id,'quantity',p_quantity,'total_paid',total_cost));
  return transfer_id;
end;
$$;
revoke all on function public.send_gift(uuid,uuid,integer,text) from public,anon;
grant execute on function public.send_gift(uuid,uuid,integer,text) to authenticated;

-- Game sessions are created and joined through server-checked functions.
create or replace function public.create_game_session(p_game_key text,p_settings jsonb default '{}'::jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare session_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_game_key not in ('ludo','domino','dice','rps','slot','match3','uno','chess') then
    raise exception 'unsupported game';
  end if;
  insert into public.game_sessions(game_key,created_by,settings,status)
  values(p_game_key,auth.uid(),coalesce(p_settings,'{}'::jsonb),'waiting')
  returning id into session_id;
  insert into public.game_players(session_id,user_id,seat)
  values(session_id,auth.uid(),1);
  return session_id;
end;
$$;
revoke all on function public.create_game_session(text,jsonb) from public,anon;
grant execute on function public.create_game_session(text,jsonb) to authenticated;

create or replace function public.join_game_session(p_session_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare game_row public.game_sessions%rowtype;
declare max_players integer;
declare next_seat integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into game_row from public.game_sessions where id=p_session_id for update;
  if not found or game_row.status<>'waiting' then raise exception 'game session unavailable'; end if;
  if exists(select 1 from public.game_players where session_id=p_session_id and user_id=auth.uid()) then
    return (select seat from public.game_players where session_id=p_session_id and user_id=auth.uid());
  end if;

  max_players := case game_row.game_key when 'ludo' then 4 when 'domino' then 4 when 'uno' then 4 when 'chess' then 2 when 'rps' then 2 else 8 end;
  select coalesce(max(seat),0)+1 into next_seat from public.game_players where session_id=p_session_id;
  if next_seat>max_players then raise exception 'game session is full'; end if;

  insert into public.game_players(session_id,user_id,seat)
  values(p_session_id,auth.uid(),next_seat);
  return next_seat;
end;
$$;
revoke all on function public.join_game_session(uuid) from public,anon;
grant execute on function public.join_game_session(uuid) to authenticated;

-- Keep user-controlled reporting, but prevent clients from changing moderation outcomes.
revoke update,delete on public.reports from authenticated;
revoke insert,update,delete on public.agency_reports from authenticated;
revoke insert,update,delete on public.missions from authenticated;
revoke insert,update,delete on public.user_missions from authenticated;

-- Authenticated users can read their own transactions and gift history through RLS only.
