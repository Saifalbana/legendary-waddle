-- LUMORA migration 007: social graph, follows and user blocks.

create table public.user_follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  following_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);
create index user_follows_following_idx
  on public.user_follows(following_id, created_at desc);

create table public.user_blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index user_blocks_blocked_idx on public.user_blocks(blocked_id);

alter table public.user_follows enable row level security;
alter table public.user_blocks enable row level security;

create policy "social follows readable by members"
  on public.user_follows for select to authenticated using (true);
create policy "users see their own blocks"
  on public.user_blocks for select to authenticated
  using (blocker_id = auth.uid());

revoke insert, update, delete on public.user_follows from authenticated;
revoke insert, update, delete on public.user_blocks from authenticated;

create or replace function public.is_blocked_between(p_user_a uuid, p_user_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = p_user_a and b.blocked_id = p_user_b)
       or (b.blocker_id = p_user_b and b.blocked_id = p_user_a)
  );
$$;
revoke all on function public.is_blocked_between(uuid, uuid) from public, anon;
grant execute on function public.is_blocked_between(uuid, uuid) to authenticated;

create or replace function public.follow_user(p_target_user uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_target_user is null or p_target_user = auth.uid() then
    raise exception 'invalid follow target';
  end if;
  if not exists (select 1 from public.profiles where id = p_target_user) then
    raise exception 'user not found';
  end if;
  if public.is_blocked_between(auth.uid(), p_target_user) then
    raise exception 'follow unavailable';
  end if;
  insert into public.user_follows(follower_id, following_id)
  values (auth.uid(), p_target_user)
  on conflict do nothing;
end;
$$;
revoke all on function public.follow_user(uuid) from public, anon;
grant execute on function public.follow_user(uuid) to authenticated;

create or replace function public.unfollow_user(p_target_user uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  delete from public.user_follows
  where follower_id = auth.uid() and following_id = p_target_user;
end;
$$;
revoke all on function public.unfollow_user(uuid) from public, anon;
grant execute on function public.unfollow_user(uuid) to authenticated;

create or replace function public.block_user(p_target_user uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_target_user is null or p_target_user = auth.uid() then
    raise exception 'invalid block target';
  end if;
  if not exists (select 1 from public.profiles where id = p_target_user) then
    raise exception 'user not found';
  end if;

  insert into public.user_blocks(blocker_id, blocked_id)
  values (auth.uid(), p_target_user)
  on conflict do nothing;

  delete from public.user_follows
  where (follower_id = auth.uid() and following_id = p_target_user)
     or (follower_id = p_target_user and following_id = auth.uid());

  delete from public.friendships
  where (requester_id = auth.uid() and addressee_id = p_target_user)
     or (requester_id = p_target_user and addressee_id = auth.uid());
end;
$$;
revoke all on function public.block_user(uuid) from public, anon;
grant execute on function public.block_user(uuid) to authenticated;

create or replace function public.unblock_user(p_target_user uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  delete from public.user_blocks
  where blocker_id = auth.uid() and blocked_id = p_target_user;
end;
$$;
revoke all on function public.unblock_user(uuid) from public, anon;
grant execute on function public.unblock_user(uuid) to authenticated;

create or replace function public.get_profile_social_counts(p_profile_id uuid)
returns table (followers_count bigint, following_count bigint)
language sql
stable
security definer
set search_path = public
as $$
  select
    (select count(*) from public.user_follows f where f.following_id = p_profile_id),
    (select count(*) from public.user_follows f where f.follower_id = p_profile_id);
$$;
revoke all on function public.get_profile_social_counts(uuid) from public, anon;
grant execute on function public.get_profile_social_counts(uuid) to authenticated;

-- Blocked pairs cannot read or send messages even if they share a conversation.
create policy "blocked users cannot read messages"
  on public.messages as restrictive for select to authenticated
  using (not exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id = messages.conversation_id
      and cm.user_id <> auth.uid()
      and public.is_blocked_between(auth.uid(), cm.user_id)
  ));
create policy "blocked users cannot send messages"
  on public.messages as restrictive for insert to authenticated
  with check (not exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id = messages.conversation_id
      and cm.user_id <> auth.uid()
      and public.is_blocked_between(auth.uid(), cm.user_id)
  ));
