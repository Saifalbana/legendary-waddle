-- LUMORA migration 020: require conversation membership before checking block relationships.
-- Apply after migrations 001-019.

create or replace function public.conversation_has_blocked_peer(
  p_conversation_id uuid,
  p_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select case
    when auth.uid() is null or p_user_id is distinct from auth.uid() then false
    when not exists (
      select 1
      from public.conversation_members caller_membership
      where caller_membership.conversation_id = p_conversation_id
        and caller_membership.user_id = auth.uid()
    ) then false
    else exists (
      select 1
      from public.conversation_members peer_membership
      where peer_membership.conversation_id = p_conversation_id
        and peer_membership.user_id <> auth.uid()
        and public.is_blocked_between(auth.uid(), peer_membership.user_id)
    )
  end;
$$;

revoke all on function public.conversation_has_blocked_peer(uuid, uuid) from public, anon;
grant execute on function public.conversation_has_blocked_peer(uuid, uuid) to authenticated;
