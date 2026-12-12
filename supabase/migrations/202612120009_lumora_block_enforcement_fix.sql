-- LUMORA migration 009: make block enforcement independent of member-row RLS.

create or replace function public.conversation_has_blocked_peer(p_conversation_id uuid, p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.conversation_members cm
    where cm.conversation_id = p_conversation_id
      and cm.user_id <> p_user_id
      and public.is_blocked_between(p_user_id, cm.user_id)
  );
$$;
revoke all on function public.conversation_has_blocked_peer(uuid, uuid) from public, anon;
grant execute on function public.conversation_has_blocked_peer(uuid, uuid) to authenticated;

drop policy if exists "blocked users cannot read messages" on public.messages;
create policy "blocked users cannot read messages"
  on public.messages as restrictive for select to authenticated
  using (not public.conversation_has_blocked_peer(conversation_id, auth.uid()));

drop policy if exists "blocked users cannot send messages" on public.messages;
create policy "blocked users cannot send messages"
  on public.messages as restrictive for insert to authenticated
  with check (not public.conversation_has_blocked_peer(conversation_id, auth.uid()));

-- Reject opening a new direct conversation with a blocked account.
create or replace function public.create_direct_conversation(p_other_user uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  new_conversation_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_other_user is null or p_other_user = auth.uid() then
    raise exception 'invalid participant';
  end if;
  if not exists (select 1 from public.profiles where id = p_other_user) then
    raise exception 'user not found';
  end if;
  if public.is_blocked_between(auth.uid(), p_other_user) then
    raise exception 'conversation unavailable';
  end if;

  select c.id into new_conversation_id
  from public.conversations c
  join public.conversation_members a
    on a.conversation_id = c.id and a.user_id = auth.uid()
  join public.conversation_members b
    on b.conversation_id = c.id and b.user_id = p_other_user
  where (select count(*) from public.conversation_members x
         where x.conversation_id = c.id) = 2
  limit 1;
  if new_conversation_id is not null then return new_conversation_id; end if;

  insert into public.conversations(is_group, created_by)
  values (false, auth.uid())
  returning id into new_conversation_id;
  insert into public.conversation_members(conversation_id, user_id)
  values (new_conversation_id, auth.uid()), (new_conversation_id, p_other_user);
  return new_conversation_id;
end;
$$;
revoke all on function public.create_direct_conversation(uuid) from public, anon;
grant execute on function public.create_direct_conversation(uuid) to authenticated;
