-- LUMORA platform foundation
-- Apply with Supabase CLI after reviewing project-specific auth and payment settings.
create extension if not exists pgcrypto;

create type public.app_role as enum ('owner','super_admin','admin','agency_manager','host','room_moderator','user');
create type public.wallet_kind as enum ('paid_coins','ludo_coins','domino_coins');
create type public.room_member_role as enum ('host','moderator','speaker','listener');
create type public.room_status as enum ('scheduled','live','ended');
create type public.message_kind as enum ('text','image','audio','system');
create type public.agency_status as enum ('pending','approved','rejected','suspended');
create type public.report_status as enum ('open','reviewing','resolved','dismissed');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (char_length(username) between 3 and 24),
  display_name text not null default 'عضو لومورا',
  avatar_url text,
  bio text not null default '' check (char_length(bio) <= 500),
  level integer not null default 1 check (level >= 1),
  xp bigint not null default 0 check (xp >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_roles (
  user_id uuid not null references public.profiles(id) on delete cascade,
  role public.app_role not null default 'user',
  agency_id uuid,
  granted_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  primary key(user_id, role)
);

create table public.wallets (
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind public.wallet_kind not null,
  balance bigint not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now(),
  primary key(user_id, kind)
);

create table public.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  kind public.wallet_kind not null,
  amount bigint not null check (amount <> 0),
  balance_after bigint not null check (balance_after >= 0),
  reason text not null,
  reference_id text,
  idempotency_key text unique,
  created_at timestamptz not null default now()
);

create table public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete cascade,
  addressee_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check(status in ('pending','accepted','blocked')),
  created_at timestamptz not null default now(),
  unique(requester_id,addressee_id),
  check(requester_id <> addressee_id)
);

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  is_group boolean not null default false,
  title text,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
create table public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key(conversation_id,user_id)
);
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id),
  kind public.message_kind not null default 'text',
  body text,
  media_path text,
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  check ((kind='text' and body is not null) or (kind<>'text' and (body is not null or media_path is not null)))
);

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  title text not null check(char_length(title) between 2 and 80),
  description text not null default '',
  status public.room_status not null default 'scheduled',
  max_seats integer not null default 8 check(max_seats between 2 and 16),
  is_private boolean not null default false,
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create table public.room_members (
  room_id uuid not null references public.rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role public.room_member_role not null default 'listener',
  seat_number integer,
  muted boolean not null default true,
  joined_at timestamptz not null default now(),
  primary key(room_id,user_id),
  unique(room_id,seat_number),
  check(seat_number is null or seat_number between 1 and 16)
);
create table public.room_messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  sender_id uuid not null references public.profiles(id),
  body text not null check(char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);

create table public.gifts (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  asset_url text,
  coin_price bigint not null check(coin_price > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create table public.gift_transfers (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id),
  recipient_id uuid not null references public.profiles(id),
  gift_id uuid not null references public.gifts(id),
  quantity integer not null default 1 check(quantity between 1 and 100),
  total_paid bigint not null check(total_paid > 0),
  created_at timestamptz not null default now()
);
create table public.inventory_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  item_type text not null,
  item_key text not null,
  quantity integer not null default 1 check(quantity >= 0),
  expires_at timestamptz,
  unique(user_id,item_type,item_key)
);
create table public.memberships (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  tier text not null check(tier in ('vip','svip')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  status text not null default 'active' check(status in ('active','expired','cancelled'))
);

create table public.game_sessions (
  id uuid primary key default gen_random_uuid(),
  game_key text not null check(game_key in ('ludo','domino','dice','rps','slot','match3','uno','chess')),
  created_by uuid not null references public.profiles(id),
  status text not null default 'waiting' check(status in ('waiting','active','finished','cancelled')),
  settings jsonb not null default '{}'::jsonb,
  state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.game_players (
  session_id uuid not null references public.game_sessions(id) on delete cascade,
  user_id uuid not null references public.profiles(id),
  seat integer not null,
  score bigint not null default 0,
  joined_at timestamptz not null default now(),
  primary key(session_id,user_id),
  unique(session_id,seat)
);

create table public.agencies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid not null references public.profiles(id),
  status public.agency_status not null default 'pending',
  created_at timestamptz not null default now()
);
alter table public.user_roles add constraint user_roles_agency_fk foreign key(agency_id) references public.agencies(id) on delete set null;
create table public.agency_members (
  agency_id uuid not null references public.agencies(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  member_role text not null default 'host' check(member_role in ('manager','host')),
  joined_at timestamptz not null default now(),
  primary key(agency_id,user_id)
);
create table public.agency_reports (
  id uuid primary key default gen_random_uuid(),
  agency_id uuid not null references public.agencies(id) on delete cascade,
  period_start date not null,
  period_end date not null,
  live_minutes bigint not null default 0,
  gifts_value bigint not null default 0,
  report jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  check(period_end >= period_start)
);

create table public.missions (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  mission_key text not null unique,
  reward_kind public.wallet_kind,
  reward_amount bigint not null default 0 check(reward_amount >= 0),
  active boolean not null default true
);
create table public.user_missions (
  user_id uuid not null references public.profiles(id) on delete cascade,
  mission_id uuid not null references public.missions(id) on delete cascade,
  progress bigint not null default 0,
  completed_at timestamptz,
  claimed_at timestamptz,
  primary key(user_id,mission_id)
);
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id),
  target_user_id uuid references public.profiles(id),
  room_id uuid references public.rooms(id),
  category text not null,
  details text not null default '',
  status public.report_status not null default 'open',
  created_at timestamptz not null default now()
);
create table public.audit_logs (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id),
  action text not null,
  target_type text not null,
  target_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index messages_conversation_created_idx on public.messages(conversation_id,created_at desc);
create index room_messages_room_created_idx on public.room_messages(room_id,created_at desc);
create index wallet_tx_user_created_idx on public.wallet_transactions(user_id,created_at desc);
create index rooms_status_created_idx on public.rooms(status,created_at desc);
create index reports_status_created_idx on public.reports(status,created_at desc);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public
as $$
declare clean_username text;
begin
  clean_username := lower(regexp_replace(coalesce(new.raw_user_meta_data->>'username','user_'||substr(new.id::text,1,8)),'[^a-zA-Z0-9_]','','g'));
  insert into public.profiles(id,username,display_name)
  values(new.id,clean_username,coalesce(new.raw_user_meta_data->>'username','عضو لومورا'))
  on conflict(id) do nothing;
  insert into public.user_roles(user_id,role) values(new.id,'user') on conflict do nothing;
  insert into public.wallets(user_id,kind,balance)
  values(new.id,'paid_coins',0),(new.id,'ludo_coins',100),(new.id,'domino_coins',100)
  on conflict(user_id,kind) do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.is_staff()
returns boolean language sql stable security definer set search_path=public
as $$
 select exists(select 1 from public.user_roles r where r.user_id=auth.uid()
 and r.role in ('owner','super_admin','admin'))
$$;

create or replace function public.is_conversation_member(cid uuid)
returns boolean language sql stable security definer set search_path=public
as $$
 select exists(select 1 from public.conversation_members cm where cm.conversation_id=cid and cm.user_id=auth.uid())
$$;
create or replace function public.is_room_member(rid uuid)
returns boolean language sql stable security definer set search_path=public
as $$
 select exists(select 1 from public.room_members rm where rm.room_id=rid and rm.user_id=auth.uid())
$$;
create or replace function public.is_game_player(sid uuid)
returns boolean language sql stable security definer set search_path=public
as $$
 select exists(select 1 from public.game_players gp where gp.session_id=sid and gp.user_id=auth.uid())
$$;
-- Wallet changes are server-only. Never expose this function to anon/authenticated clients.
create or replace function public.apply_wallet_delta(
 p_user_id uuid,p_kind public.wallet_kind,p_amount bigint,p_reason text,p_reference_id text default null,p_idempotency_key text default null
) returns bigint language plpgsql security definer set search_path=public
as $$
declare new_balance bigint;
begin
 if p_amount=0 then raise exception 'zero amount'; end if;
 if p_idempotency_key is not null and exists(select 1 from public.wallet_transactions where idempotency_key=p_idempotency_key) then
   return (select balance_after from public.wallet_transactions where idempotency_key=p_idempotency_key);
 end if;
 update public.wallets set balance=balance+p_amount,updated_at=now()
 where user_id=p_user_id and kind=p_kind and balance+p_amount>=0
 returning balance into new_balance;
 if not found then raise exception 'wallet missing or insufficient balance'; end if;
 insert into public.wallet_transactions(user_id,kind,amount,balance_after,reason,reference_id,idempotency_key)
 values(p_user_id,p_kind,p_amount,new_balance,p_reason,p_reference_id,p_idempotency_key);
 return new_balance;
end $$;
revoke all on function public.apply_wallet_delta(uuid,public.wallet_kind,bigint,text,text,text) from public,anon,authenticated;
grant execute on function public.apply_wallet_delta(uuid,public.wallet_kind,bigint,text,text,text) to service_role;

alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;
alter table public.wallets enable row level security;
alter table public.wallet_transactions enable row level security;
alter table public.friendships enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.rooms enable row level security;
alter table public.room_members enable row level security;
alter table public.room_messages enable row level security;
alter table public.gifts enable row level security;
alter table public.gift_transfers enable row level security;
alter table public.inventory_items enable row level security;
alter table public.memberships enable row level security;
alter table public.game_sessions enable row level security;
alter table public.game_players enable row level security;
alter table public.agencies enable row level security;
alter table public.agency_members enable row level security;
alter table public.agency_reports enable row level security;
alter table public.missions enable row level security;
alter table public.user_missions enable row level security;
alter table public.reports enable row level security;
alter table public.audit_logs enable row level security;

create policy "profiles readable by signed-in users" on public.profiles for select to authenticated using(true);
create policy "users update own profile" on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy "roles visible to self or staff" on public.user_roles for select to authenticated using(user_id=auth.uid() or public.is_staff());
create policy "wallets visible to owner" on public.wallets for select to authenticated using(user_id=auth.uid());
create policy "wallet transactions visible to owner" on public.wallet_transactions for select to authenticated using(user_id=auth.uid());
create policy "friendships visible to participants" on public.friendships for select to authenticated using(requester_id=auth.uid() or addressee_id=auth.uid());
create policy "send friend request" on public.friendships for insert to authenticated with check(requester_id=auth.uid());
create policy "participants update friendship" on public.friendships for update to authenticated using(requester_id=auth.uid() or addressee_id=auth.uid()) with check(requester_id=auth.uid() or addressee_id=auth.uid());
create policy "conversations visible to members" on public.conversations for select to authenticated using(public.is_conversation_member(id));
create policy "members visible to conversation members" on public.conversation_members for select to authenticated using(public.is_conversation_member(conversation_id));
create policy "messages visible to conversation members" on public.messages for select to authenticated using(public.is_conversation_member(conversation_id));
create policy "send message as self in member conversation" on public.messages for insert to authenticated with check(sender_id=auth.uid() and public.is_conversation_member(conversation_id));
create policy "rooms readable" on public.rooms for select to authenticated using(status<>'ended' or owner_id=auth.uid() or public.is_staff());
create policy "create room as owner" on public.rooms for insert to authenticated with check(owner_id=auth.uid());
create policy "room owner updates room" on public.rooms for update to authenticated using(owner_id=auth.uid() or public.is_staff()) with check(owner_id=auth.uid() or public.is_staff());
create policy "room members visible to room members" on public.room_members for select to authenticated using(user_id=auth.uid() or public.is_room_member(room_id));
create policy "join room as listener only" on public.room_members for insert to authenticated with check(user_id=auth.uid() and role='listener' and seat_number is null);
create policy "leave own room membership" on public.room_members for delete to authenticated using(user_id=auth.uid() or public.is_staff());
create policy "room messages readable by members" on public.room_messages for select to authenticated using(public.is_room_member(room_id));
create policy "room members send messages" on public.room_messages for insert to authenticated with check(sender_id=auth.uid() and public.is_room_member(room_id));
create policy "active gifts readable" on public.gifts for select to authenticated using(is_active);
create policy "gift transfers visible to participants" on public.gift_transfers for select to authenticated using(sender_id=auth.uid() or recipient_id=auth.uid());
create policy "inventory visible to owner" on public.inventory_items for select to authenticated using(user_id=auth.uid());
create policy "memberships visible to owner" on public.memberships for select to authenticated using(user_id=auth.uid());
create policy "game sessions visible to players" on public.game_sessions for select to authenticated using(created_by=auth.uid() or exists(select 1 from public.game_players gp where gp.session_id=id and gp.user_id=auth.uid()));
create policy "create game session" on public.game_sessions for insert to authenticated with check(created_by=auth.uid());
create policy "game players visible to players" on public.game_players for select to authenticated using(user_id=auth.uid() or public.is_game_player(session_id));
create policy "join game as self" on public.game_players for insert to authenticated with check(user_id=auth.uid());
create policy "approved agencies readable" on public.agencies for select to authenticated using(status='approved' or owner_id=auth.uid() or public.is_staff());
create policy "request own agency" on public.agencies for insert to authenticated with check(owner_id=auth.uid());
create policy "agency members visible to agency" on public.agency_members for select to authenticated using(user_id=auth.uid() or exists(select 1 from public.agency_members mine where mine.agency_id=public.agency_members.agency_id and mine.user_id=auth.uid()));
create policy "agency reports visible to agency managers" on public.agency_reports for select to authenticated using(public.is_staff() or exists(select 1 from public.agency_members am where am.agency_id=agency_id and am.user_id=auth.uid() and am.member_role='manager'));
create policy "missions readable" on public.missions for select to authenticated using(active);
create policy "user missions own" on public.user_missions for select to authenticated using(user_id=auth.uid());
create policy "submit own report" on public.reports for insert to authenticated with check(reporter_id=auth.uid());
create policy "reports visible to reporter or staff" on public.reports for select to authenticated using(reporter_id=auth.uid() or public.is_staff());
create policy "audit logs staff only" on public.audit_logs for select to authenticated using(public.is_staff());

-- No client-facing policy permits self-promotion to host/moderator/admin or direct balance edits.
