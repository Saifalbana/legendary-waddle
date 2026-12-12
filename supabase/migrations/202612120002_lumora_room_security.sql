-- LUMORA room lifecycle and permission hardening.
-- Apply after 202612120001_lumora_platform_foundation.sql.

-- Room owners become hosts atomically when a room is created.
create or replace function public.add_room_owner_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.room_members(room_id,user_id,role,muted)
  values(new.id,new.owner_id,'host',false)
  on conflict(room_id,user_id) do update set role='host';
  return new;
end;
$$;

drop trigger if exists rooms_add_owner_membership on public.rooms;
create trigger rooms_add_owner_membership
after insert on public.rooms
for each row execute function public.add_room_owner_membership();

-- Prevent clients from changing progression fields through the profile update policy.
revoke update on public.profiles from authenticated;
grant update(display_name,avatar_url,bio) on public.profiles to authenticated;

-- Avoid recursive RLS evaluation when checking agency membership.
create or replace function public.is_agency_member(aid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists(
    select 1 from public.agency_members am
    where am.agency_id=aid and am.user_id=auth.uid()
  );
$$;
revoke all on function public.is_agency_member(uuid) from public, anon;
grant execute on function public.is_agency_member(uuid) to authenticated;

drop policy if exists "agency members visible to agency" on public.agency_members;
create policy "agency members visible to agency"
on public.agency_members for select to authenticated
using(user_id=auth.uid() or public.is_staff() or public.is_agency_member(agency_id));

-- A room can only be started or ended by its owner or platform staff.
create or replace function public.set_room_status(p_room_id uuid,p_status public.room_status)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare room_owner uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select owner_id into room_owner from public.rooms where id=p_room_id for update;
  if not found then raise exception 'room not found'; end if;
  if room_owner<>auth.uid() and not public.is_staff() then
    raise exception 'not allowed to manage this room';
  end if;
  if p_status='scheduled' then raise exception 'invalid room transition'; end if;
  if p_status='live' then
    update public.rooms set status='live',ended_at=null where id=p_room_id and status='scheduled';
    if not found then raise exception 'room cannot be started from its current state'; end if;
  elsif p_status='ended' then
    update public.rooms set status='ended',ended_at=now() where id=p_room_id and status='live';
    if not found then raise exception 'room is not live'; end if;
  end if;
end;
$$;
revoke all on function public.set_room_status(uuid,public.room_status) from public,anon;
grant execute on function public.set_room_status(uuid,public.room_status) to authenticated;

-- Only the room owner or platform staff can change member speaking role or seat.
create or replace function public.manage_room_member(
  p_room_id uuid,
  p_user_id uuid,
  p_role public.room_member_role,
  p_seat_number integer default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare room_owner uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select owner_id into room_owner from public.rooms where id=p_room_id;
  if not found then raise exception 'room not found'; end if;
  if room_owner<>auth.uid() and not public.is_staff() then
    raise exception 'not allowed to manage room members';
  end if;
  if p_role='host' and p_user_id<>room_owner then
    raise exception 'only the room owner can be host';
  end if;
  if p_seat_number is not null and (p_seat_number<1 or p_seat_number>16) then
    raise exception 'invalid seat number';
  end if;
  update public.room_members
  set role=p_role,seat_number=p_seat_number,muted=(p_role='listener')
  where room_id=p_room_id and user_id=p_user_id;
  if not found then raise exception 'room member not found'; end if;
end;
$$;
revoke all on function public.manage_room_member(uuid,uuid,public.room_member_role,integer) from public,anon;
grant execute on function public.manage_room_member(uuid,uuid,public.room_member_role,integer) to authenticated;

-- Join public rooms as a listener; private rooms require a future invitation flow.
create or replace function public.join_public_room(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare room_record public.rooms%rowtype;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into room_record from public.rooms where id=p_room_id;
  if not found or room_record.status='ended' then raise exception 'room unavailable'; end if;
  if room_record.is_private then raise exception 'private room invitation required'; end if;
  insert into public.room_members(room_id,user_id,role,seat_number,muted)
  values(p_room_id,auth.uid(),'listener',null,true)
  on conflict(room_id,user_id) do nothing;
end;
$$;
revoke all on function public.join_public_room(uuid) from public,anon;
grant execute on function public.join_public_room(uuid) to authenticated;

-- Do not allow clients to join rooms by inserting arbitrary member roles directly.
drop policy if exists "join room as listener only" on public.room_members;

-- Scope agency reports to the manager's own agency (not any agency).
drop policy if exists "agency reports visible to agency managers" on public.agency_reports;
create policy "agency reports visible to agency managers"
on public.agency_reports for select to authenticated
using(public.is_staff() or exists(
  select 1 from public.agency_members am
  where am.agency_id=agency_reports.agency_id
    and am.user_id=auth.uid()
    and am.member_role='manager'
));
