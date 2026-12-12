-- Final access hardening for the initial LUMORA backend foundation.
-- Apply after migrations 001-003.

-- Client sessions must be created through create_game_session so the creator is seated.
revoke insert, update, delete on public.game_sessions from authenticated;

-- Profile registration must always produce a valid, collision-resistant username.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  clean_username text;
  candidate text;
begin
  clean_username := lower(regexp_replace(coalesce(new.raw_user_meta_data->>'username',''),'[^a-zA-Z0-9_]','','g'));
  if char_length(clean_username)<3 then
    clean_username := 'user_'||substr(replace(new.id::text,'-',''),1,10);
  end if;
  candidate := left(clean_username,14)||'_'||substr(replace(new.id::text,'-',''),1,8);

  insert into public.profiles(id,username,display_name)
  values(new.id,candidate,coalesce(nullif(new.raw_user_meta_data->>'username',''),'عضو لومورا'))
  on conflict(id) do nothing;

  insert into public.user_roles(user_id,role)
  values(new.id,'user') on conflict do nothing;

  insert into public.wallets(user_id,kind,balance)
  values(new.id,'paid_coins',0),(new.id,'ludo_coins',100),(new.id,'domino_coins',100)
  on conflict(user_id,kind) do nothing;
  return new;
end;
$$;

-- Friend requests can only be accepted by the recipient, and either participant may remove them.
create or replace function public.respond_friend_request(p_friendship_id uuid,p_accept boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_accept then
    update public.friendships
    set status='accepted'
    where id=p_friendship_id and addressee_id=auth.uid() and status='pending';
    if not found then raise exception 'friend request unavailable'; end if;
  else
    delete from public.friendships
    where id=p_friendship_id and (requester_id=auth.uid() or addressee_id=auth.uid());
    if not found then raise exception 'friend request unavailable'; end if;
  end if;
end;
$$;
revoke all on function public.respond_friend_request(uuid,boolean) from public,anon;
grant execute on function public.respond_friend_request(uuid,boolean) to authenticated;

-- Remove direct status changes; friend requests are created only in pending state.
revoke update,delete on public.friendships from authenticated;
grant delete on public.friendships to authenticated;

-- Restrict gift catalogue mutations to trusted backend/admin operations.
revoke insert,update,delete on public.gifts from authenticated;

-- Users can submit a report but cannot choose its moderation state or alter another user's report.
revoke update,delete on public.reports from authenticated;

-- Never expose service-only wallet mutation to normal API roles.
revoke all on function public.apply_wallet_delta(uuid,public.wallet_kind,bigint,text,text,text) from public,anon,authenticated;
grant execute on function public.apply_wallet_delta(uuid,public.wallet_kind,bigint,text,text,text) to service_role;

-- Force client-created friend requests and agency/room records into safe initial states.
drop policy if exists "send friend request" on public.friendships;
create policy "send friend request"
on public.friendships for insert to authenticated
with check(requester_id=auth.uid() and status='pending');

revoke insert on public.rooms from authenticated;
grant insert(owner_id,title,description,max_seats,is_private) on public.rooms to authenticated;

revoke insert on public.agencies from authenticated;
grant insert(name,owner_id) on public.agencies to authenticated;

revoke insert on public.reports from authenticated;
grant insert(reporter_id,target_user_id,room_id,category,details) on public.reports to authenticated;

drop policy if exists "send message as self in member conversation" on public.messages;
create policy "send message as self in member conversation"
on public.messages for insert to authenticated
with check(sender_id=auth.uid() and kind<>'system' and public.is_conversation_member(conversation_id));
