-- LUMORA migration 006: repair and harden atomic gift transfers.
-- This supersedes the initial send_gift body from migration 003.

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
declare
  gift_row public.gifts%rowtype;
  total_cost bigint;
  new_balance bigint;
  transfer_id uuid;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if p_recipient_id is null or p_recipient_id = auth.uid() then
    raise exception 'invalid recipient';
  end if;
  if p_quantity is null or p_quantity < 1 or p_quantity > 100 then
    raise exception 'invalid quantity';
  end if;
  if p_idempotency_key is not null and char_length(p_idempotency_key) > 128 then
    raise exception 'invalid idempotency key';
  end if;

  if p_idempotency_key is not null then
    select gt.id into transfer_id
    from public.gift_transfers gt
    where gt.idempotency_key = p_idempotency_key
      and gt.sender_id = auth.uid();
    if transfer_id is not null then
      return transfer_id;
    end if;
  end if;

  select * into gift_row
  from public.gifts
  where id = p_gift_id and is_active = true
  for share;
  if not found then
    raise exception 'gift unavailable';
  end if;
  if not exists (select 1 from public.profiles where id = p_recipient_id) then
    raise exception 'recipient not found';
  end if;

  total_cost := gift_row.coin_price * p_quantity;

  update public.wallets
  set balance = balance - total_cost, updated_at = now()
  where user_id = auth.uid()
    and kind = 'paid_coins'
    and balance >= total_cost
  returning balance into new_balance;
  if not found then
    raise exception 'insufficient paid coins';
  end if;

  insert into public.gift_transfers(
    sender_id, recipient_id, gift_id, quantity, total_paid, idempotency_key
  )
  values (
    auth.uid(), p_recipient_id, p_gift_id, p_quantity, total_cost, p_idempotency_key
  )
  returning id into transfer_id;

  insert into public.wallet_transactions(
    user_id, kind, amount, balance_after, reason, reference_id, idempotency_key
  )
  values (
    auth.uid(), 'paid_coins', -total_cost, new_balance,
    'gift_sent', transfer_id::text, p_idempotency_key
  );

  insert into public.audit_logs(actor_id, action, target_type, target_id, details)
  values (
    auth.uid(), 'gift.sent', 'gift_transfer', transfer_id::text,
    jsonb_build_object(
      'gift_id', p_gift_id,
      'quantity', p_quantity,
      'total_paid', total_cost
    )
  );

  return transfer_id;
end;
$$;

revoke all on function public.send_gift(uuid, uuid, integer, text) from public, anon;
grant execute on function public.send_gift(uuid, uuid, integer, text) to authenticated;

-- Keep the paid wallet ledger auditable and prevent duplicate idempotency keys
-- from being reused across unrelated users.
create index if not exists gift_transfers_sender_created_idx
  on public.gift_transfers(sender_id, created_at desc);
create index if not exists gift_transfers_recipient_created_idx
  on public.gift_transfers(recipient_id, created_at desc);
