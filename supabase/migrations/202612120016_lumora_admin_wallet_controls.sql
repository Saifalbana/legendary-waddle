-- Staff-controlled wallet adjustments. All balance changes remain inside the wallet ledger.
create or replace function public.admin_adjust_wallet(
  p_target_user_id uuid,
  p_kind public.wallet_kind,
  p_amount bigint,
  p_reason text,
  p_idempotency_key text
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  prior_tx public.wallet_transactions%rowtype;
  new_balance bigint;
  clean_reason text := left(trim(coalesce(p_reason,'')),500);
begin
  if auth.uid() is null or not public.has_staff_role() then
    raise exception 'staff permission required';
  end if;
  if p_target_user_id is null then raise exception 'target user is required'; end if;
  if p_amount is null or p_amount = 0 or abs(p_amount) > 1000000000 then
    raise exception 'amount must be between -1000000000 and 1000000000, excluding zero';
  end if;
  if clean_reason = '' then raise exception 'reason is required'; end if;
  if p_idempotency_key is null or char_length(p_idempotency_key) < 16 or char_length(p_idempotency_key) > 120 then
    raise exception 'valid idempotency key is required';
  end if;
  perform 1 from public.profiles where id = p_target_user_id;
  if not found then raise exception 'target user not found'; end if;

  select * into prior_tx
  from public.wallet_transactions
  where idempotency_key = p_idempotency_key
  for update;
  if found then
    if prior_tx.user_id <> p_target_user_id
      or prior_tx.kind <> p_kind
      or prior_tx.amount <> p_amount
      or prior_tx.reason <> ('admin_adjustment: ' || clean_reason)
      or prior_tx.reference_id is distinct from auth.uid()::text then
      raise exception 'idempotency key already used with different adjustment details';
    end if;
    return prior_tx.balance_after;
  end if;

  new_balance := public.apply_wallet_delta(
    p_target_user_id, p_kind, p_amount,
    'admin_adjustment: ' || clean_reason,
    auth.uid()::text, p_idempotency_key
  );

  insert into public.audit_logs(actor_id, action, target_type, target_id, details)
  values (
    auth.uid(), 'wallet.admin_adjusted', 'user', p_target_user_id::text,
    jsonb_build_object(
      'wallet_kind', p_kind, 'amount', p_amount,
      'balance_after', new_balance, 'reason', clean_reason,
      'idempotency_key', p_idempotency_key
    )
  );
  return new_balance;
end;
$$;

revoke all on function public.admin_adjust_wallet(uuid,public.wallet_kind,bigint,text,text) from public, anon;
grant execute on function public.admin_adjust_wallet(uuid,public.wallet_kind,bigint,text,text) to authenticated;
