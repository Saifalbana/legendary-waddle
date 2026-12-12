-- LUMORA PK battles, progression and server-settled payment records.
-- Apply after migrations 001-012. Payment provider webhook signature verification remains in the trusted server/Edge Function.
create type public.pk_battle_status as enum ('waiting','live','settled','cancelled');

create table public.pk_battles (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references public.profiles(id),
  team_size smallint not null check (team_size in (4,8)),
  status public.pk_battle_status not null default 'waiting',
  starts_at timestamptz,
  ends_at timestamptz,
  team_a_score bigint not null default 0 check(team_a_score >= 0),
  team_b_score bigint not null default 0 check(team_b_score >= 0),
  winner_team smallint check(winner_team in (1,2)),
  created_at timestamptz not null default now(),
  settled_at timestamptz,
  check (ends_at is null or starts_at is null or ends_at >= starts_at)
);

create table public.pk_battle_members (
  battle_id uuid not null references public.pk_battles(id) on delete cascade,
  user_id uuid not null references public.profiles(id),
  team smallint not null check(team in (1,2)),
  seat smallint not null check(seat between 1 and 8),
  joined_at timestamptz not null default now(),
  primary key(battle_id,user_id),
  unique(battle_id,team,seat)
);

create index pk_battles_status_created_idx on public.pk_battles(status,created_at desc);
create index pk_members_user_idx on public.pk_battle_members(user_id,battle_id);

create table public.payment_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  provider text not null,
  provider_payment_id text,
  currency text not null,
  amount_minor bigint not null check(amount_minor > 0),
  coins bigint not null check(coins > 0),
  status text not null default 'pending' check(status in ('pending','paid','failed','refunded')),
  idempotency_key text not null unique,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  unique(provider,provider_payment_id)
);
create index payment_orders_user_created_idx on public.payment_orders(user_id,created_at desc);

create table public.pk_score_events (
  id uuid primary key default gen_random_uuid(),
  battle_id uuid not null references public.pk_battles(id) on delete cascade,
  team smallint not null check(team in (1,2)),
  points bigint not null check(points > 0),
  idempotency_key text not null unique,
  created_at timestamptz not null default now()
);

alter table public.memberships add column grant_reference text unique;

create table public.progression_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  event_key text not null,
  xp_awarded bigint not null check(xp_awarded > 0),
  reference_id text,
  idempotency_key text not null unique,
  created_at timestamptz not null default now()
);
create index progression_events_user_created_idx on public.progression_events(user_id,created_at desc);

alter table public.pk_battles enable row level security;
alter table public.pk_battle_members enable row level security;
alter table public.payment_orders enable row level security;
alter table public.progression_events enable row level security;
alter table public.pk_score_events enable row level security;

create policy "PK battles visible to authenticated users" on public.pk_battles
 for select to authenticated using (true);
create policy "PK members visible to authenticated users" on public.pk_battle_members
 for select to authenticated using (true);
create policy "users view own payment orders" on public.payment_orders
 for select to authenticated using (user_id=auth.uid());
create policy "users view own progression events" on public.progression_events
 for select to authenticated using (user_id=auth.uid());
create policy "PK score events visible to authenticated users" on public.pk_score_events
 for select to authenticated using (exists(select 1 from public.pk_battle_members m where m.battle_id=pk_score_events.battle_id and m.user_id=auth.uid()));

create or replace function public.create_pk_battle(p_team_size smallint)
returns uuid language plpgsql security definer set search_path=public
as $$
declare battle_id uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if p_team_size not in (4,8) then raise exception 'team size must be 4 or 8'; end if;
 insert into public.pk_battles(created_by,team_size) values(auth.uid(),p_team_size) returning id into battle_id;
 insert into public.pk_battle_members(battle_id,user_id,team,seat)
 values(battle_id,auth.uid(),1,1);
 return battle_id;
end $$;

create or replace function public.start_pk_battle(p_battle_id uuid)
returns void language plpgsql security definer set search_path=public
as $$
declare battle_row public.pk_battles%rowtype; team_a integer; team_b integer;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 select * into battle_row from public.pk_battles where id=p_battle_id for update;
 if not found or battle_row.created_by<>auth.uid() or battle_row.status<>'waiting' then
   raise exception 'only the battle creator can start a waiting battle';
 end if;
 select count(*) filter(where team=1),count(*) filter(where team=2)
 into team_a,team_b from public.pk_battle_members where battle_id=p_battle_id;
 if team_a<>battle_row.team_size or team_b<>battle_row.team_size then
   raise exception 'both teams must be full before start';
 end if;
 update public.pk_battles set status='live',starts_at=now() where id=p_battle_id;
end $$;

create or replace function public.join_pk_battle(p_battle_id uuid,p_team smallint)
returns void language plpgsql security definer set search_path=public
as $$
declare battle_row public.pk_battles%rowtype; next_seat integer;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 select * into battle_row from public.pk_battles where id=p_battle_id for update;
 if not found or battle_row.status<>'waiting' then raise exception 'battle is not accepting players'; end if;
 if p_team not in (1,2) then raise exception 'invalid team'; end if;
 select coalesce(max(seat),0)+1 into next_seat from public.pk_battle_members
 where battle_id=p_battle_id and team=p_team;
 if next_seat>battle_row.team_size then raise exception 'team is full'; end if;
 insert into public.pk_battle_members(battle_id,user_id,team,seat)
 values(p_battle_id,auth.uid(),p_team,next_seat);
end $$;

-- Called only by a trusted server after authenticating the room/battle event.
create or replace function public.record_pk_score(
 p_battle_id uuid,p_team smallint,p_points bigint,p_idempotency_key text
) returns void language plpgsql security definer set search_path=public
as $$
declare existing_event public.pk_score_events%rowtype;
begin
 if auth.role()<>'service_role' then raise exception 'service role required'; end if;
 if p_team not in (1,2) or p_points<=0 or p_points>1000000 or p_idempotency_key is null or length(p_idempotency_key) not between 1 and 160 then
   raise exception 'invalid score event';
 end if;
 insert into public.pk_score_events(battle_id,team,points,idempotency_key)
 values(p_battle_id,p_team,p_points,p_idempotency_key) on conflict(idempotency_key) do nothing;
 if not found then
   select * into existing_event from public.pk_score_events where idempotency_key=p_idempotency_key;
   if existing_event.battle_id<>p_battle_id or existing_event.team<>p_team or existing_event.points<>p_points then
     raise exception 'score idempotency key reused with different event';
   end if;
   return;
 end if;
 update public.pk_battles set
   team_a_score=team_a_score+case when p_team=1 then p_points else 0 end,
   team_b_score=team_b_score+case when p_team=2 then p_points else 0 end
 where id=p_battle_id and status='live';
 if not found then raise exception 'battle is not live'; end if;
end $$;

create or replace function public.award_user_xp(
 p_user_id uuid,p_xp bigint,p_event_key text,p_reference_id text,p_idempotency_key text
) returns integer language plpgsql security definer set search_path=public
as $$
declare new_level integer; event_id uuid; existing_event public.progression_events%rowtype;
begin
 if auth.role()<>'service_role' then raise exception 'service role required'; end if;
 if p_xp<=0 or p_xp>100000 or p_idempotency_key is null or length(p_event_key) not between 1 and 80 then
   raise exception 'invalid XP award';
 end if;
 insert into public.progression_events(user_id,event_key,xp_awarded,reference_id,idempotency_key)
 values(p_user_id,p_event_key,p_xp,p_reference_id,p_idempotency_key)
 on conflict(idempotency_key) do nothing returning id into event_id;
 if event_id is null then
   select * into existing_event from public.progression_events where idempotency_key=p_idempotency_key;
   if existing_event.user_id<>p_user_id or existing_event.xp_awarded<>p_xp
      or existing_event.event_key<>p_event_key or existing_event.reference_id is distinct from p_reference_id then
     raise exception 'XP idempotency key reused with different event';
   end if;
   return (select level from public.profiles where id=p_user_id);
 end if;
 update public.profiles set xp=xp+p_xp,
   level=greatest(1,floor(sqrt((xp+p_xp)::numeric/100))::integer+1),
   updated_at=now()
 where id=p_user_id returning level into new_level;
 if not found then raise exception 'profile not found'; end if;
 return new_level;
end $$;

create or replace function public.grant_membership(
 p_user_id uuid,p_tier text,p_duration_days integer,p_reference text
) returns uuid language plpgsql security definer set search_path=public
as $$
declare membership_id uuid;
begin
 if auth.role()<>'service_role' then raise exception 'service role required'; end if;
 if p_user_id is null or p_tier not in ('vip','svip') or p_duration_days not between 1 and 3650
    or p_reference is null or length(trim(p_reference)) not between 1 and 160 then
   raise exception 'invalid membership grant';
 end if;
 insert into public.memberships(user_id,tier,starts_at,ends_at,status,grant_reference)
 values(p_user_id,p_tier,now(),now()+make_interval(days=>p_duration_days),'active',p_reference)
 on conflict(grant_reference) do nothing returning id into membership_id;
 if membership_id is null then
   select id into membership_id from public.memberships
   where grant_reference=p_reference and user_id=p_user_id and tier=p_tier;
   if membership_id is null then raise exception 'membership reference already used'; end if;
 end if;
 return membership_id;
end $$;

-- Payment order creation and settlement are server-only; never expose a client-side "paid" switch.
create or replace function public.create_payment_order(
 p_user_id uuid,p_provider text,p_currency text,p_amount_minor bigint,p_coins bigint,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=public
as $$
declare order_id uuid;
begin
 if auth.role()<>'service_role' then raise exception 'service role required'; end if;
 if p_user_id is null or p_provider is null or length(trim(p_provider)) not between 1 and 40
    or p_currency is null or length(trim(p_currency))<>3
    or p_amount_minor<=0 or p_coins<=0 or p_idempotency_key is null
    or length(p_idempotency_key) not between 1 and 160 then
   raise exception 'invalid payment order';
 end if;
 insert into public.payment_orders(user_id,provider,currency,amount_minor,coins,idempotency_key)
 values(p_user_id,lower(trim(p_provider)),upper(trim(p_currency)),p_amount_minor,p_coins,p_idempotency_key)
 on conflict(idempotency_key) do nothing returning id into order_id;
 if order_id is null then
   select id into order_id from public.payment_orders
   where idempotency_key=p_idempotency_key and user_id=p_user_id
     and provider=lower(trim(p_provider)) and currency=upper(trim(p_currency))
     and amount_minor=p_amount_minor and coins=p_coins;
   if order_id is null then raise exception 'idempotency key already used with different order details'; end if;
 end if;
 return order_id;
end $$;

create or replace function public.settle_payment_order(
 p_order_id uuid,p_provider_payment_id text
) returns bigint language plpgsql security definer set search_path=public
as $$
declare order_row public.payment_orders%rowtype; balance_now bigint;
begin
 if auth.role()<>'service_role' then raise exception 'service role required'; end if;
 select * into order_row from public.payment_orders where id=p_order_id for update;
 if not found then raise exception 'payment order not found'; end if;
 if p_provider_payment_id is null or length(trim(p_provider_payment_id)) not between 1 and 200 then
   raise exception 'verified provider payment id is required';
 end if;
 if order_row.status='paid' then
   if order_row.provider_payment_id<>trim(p_provider_payment_id) then raise exception 'order already settled with a different provider payment'; end if;
   return (select balance from public.wallets where user_id=order_row.user_id and kind='paid_coins');
 end if;
 if order_row.status<>'pending' then raise exception 'payment order is not pending'; end if;
 update public.payment_orders set status='paid',provider_payment_id=trim(p_provider_payment_id),paid_at=now()
 where id=p_order_id;
 balance_now:=public.apply_wallet_delta(order_row.user_id,'paid_coins',order_row.coins,
   'verified payment',p_order_id::text,'payment-order:'||p_order_id::text);
 return balance_now;
end $$;

revoke all on function public.create_pk_battle(smallint) from public,anon;
revoke all on function public.join_pk_battle(uuid,smallint) from public,anon;
revoke all on function public.start_pk_battle(uuid) from public,anon;
grant execute on function public.create_pk_battle(smallint) to authenticated;
grant execute on function public.join_pk_battle(uuid,smallint) to authenticated;
grant execute on function public.start_pk_battle(uuid) to authenticated;
revoke all on function public.record_pk_score(uuid,smallint,bigint,text) from public,anon,authenticated;
revoke all on function public.award_user_xp(uuid,bigint,text,text,text) from public,anon,authenticated;
revoke all on function public.create_payment_order(uuid,text,text,bigint,bigint,text) from public,anon,authenticated;
revoke all on function public.grant_membership(uuid,text,integer,text) from public,anon,authenticated;
revoke all on function public.settle_payment_order(uuid,text) from public,anon,authenticated;
grant execute on function public.record_pk_score(uuid,smallint,bigint,text) to service_role;
grant execute on function public.award_user_xp(uuid,bigint,text,text,text) to service_role;
grant execute on function public.create_payment_order(uuid,text,text,bigint,bigint,text) to service_role;
grant execute on function public.grant_membership(uuid,text,integer,text) to service_role;
grant execute on function public.settle_payment_order(uuid,text) to service_role;
