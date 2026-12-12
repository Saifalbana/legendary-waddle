-- LUMORA migration 019: prevent authenticated callers from probing other users' block relationships.
-- Apply after migrations 001-018.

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
    else exists (
      select 1
      from public.conversation_members cm
      where cm.conversation_id = p_conversation_id
        and cm.user_id <> auth.uid()
        and public.is_blocked_between(auth.uid(), cm.user_id)
    )
  end;
$$;

revoke all on function public.conversation_has_blocked_peer(uuid, uuid) from public, anon;
grant execute on function public.conversation_has_blocked_peer(uuid, uuid) to authenticated;
