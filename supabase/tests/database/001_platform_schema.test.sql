begin;

create extension if not exists pgtap with schema extensions;

select plan(11);

select has_table('public', 'profiles', 'profiles table exists');
select has_table('public', 'wallets', 'wallets table exists');
select has_table('public', 'conversations', 'conversations table exists');
select has_table('public', 'messages', 'messages table exists');
select has_table('public', 'room_members', 'room membership table exists');

select ok(
  to_regprocedure('public.conversation_has_blocked_peer(uuid,uuid)') is not null,
  'block-check helper exists'
);
select ok(
  has_function_privilege('authenticated', 'public.conversation_has_blocked_peer(uuid,uuid)', 'EXECUTE'),
  'authenticated users can execute the block-check helper'
);
select ok(
  not has_function_privilege('anon', 'public.conversation_has_blocked_peer(uuid,uuid)', 'EXECUTE'),
  'anonymous users cannot execute the block-check helper'
);
select ok(
  (select p.prosecdef
   from pg_proc p
   where p.oid = 'public.conversation_has_blocked_peer(uuid,uuid)'::regprocedure),
  'block-check helper runs as security definer'
);
select ok(
  exists (
    select 1 from pg_proc p
    where p.oid = 'public.conversation_has_blocked_peer(uuid,uuid)'::regprocedure
      and 'search_path=public' = any(coalesce(p.proconfig, array[]::text[]))
  ),
  'block-check helper pins search_path to public'
);

select ok(
  exists (
    select 1 from pg_proc p
    where p.oid = 'public.conversation_has_blocked_peer(uuid,uuid)'::regprocedure
      and p.prosrc like '%caller_membership.user_id = auth.uid()%'
      and p.prosrc like '%caller_membership.conversation_id = p_conversation_id%'
  ),
  'block-check helper requires the caller to belong to the conversation'
);

select * from finish();
rollback;
