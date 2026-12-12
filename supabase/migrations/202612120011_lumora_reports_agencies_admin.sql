-- LUMORA migration 011: reports, agency applications and scoped moderation RPCs.

create or replace function public.has_staff_role()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_roles r
    where r.user_id = auth.uid()
      and r.role in ('owner','super_admin','admin')
  );
$$;
revoke all on function public.has_staff_role() from public, anon;
grant execute on function public.has_staff_role() to authenticated;

create or replace function public.submit_report(
  p_category text,
  p_details text default '',
  p_target_user_id uuid default null,
  p_room_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare report_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_category not in ('harassment','spam','fraud','inappropriate_content','impersonation','other') then
    raise exception 'invalid report category';
  end if;
  if p_target_user_id is null and p_room_id is null then
    raise exception 'report must identify a user or room';
  end if;
  if p_target_user_id = auth.uid() then raise exception 'cannot report yourself'; end if;
  if char_length(coalesce(p_details,'')) > 2000 then raise exception 'report details too long'; end if;
  if p_target_user_id is not null and not exists(select 1 from public.profiles where id=p_target_user_id) then
    raise exception 'target user not found';
  end if;
  if p_room_id is not null and not exists(select 1 from public.rooms where id=p_room_id) then
    raise exception 'room not found';
  end if;

  insert into public.reports(reporter_id,target_user_id,room_id,category,details)
  values(auth.uid(),p_target_user_id,p_room_id,p_category,coalesce(p_details,''))
  returning id into report_id;
  return report_id;
end;
$$;
revoke all on function public.submit_report(text,text,uuid,uuid) from public, anon;
grant execute on function public.submit_report(text,text,uuid,uuid) to authenticated;

create or replace function public.review_report(p_report_id uuid,p_status public.report_status,p_note text default '')
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.has_staff_role() then raise exception 'staff permission required'; end if;
  if p_status not in ('reviewing','resolved','dismissed') then raise exception 'invalid report status'; end if;
  if char_length(coalesce(p_note,'')) > 1000 then raise exception 'review note too long'; end if;

  update public.reports set status=p_status where id=p_report_id;
  if not found then raise exception 'report not found'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values(auth.uid(),'report.reviewed','report',p_report_id::text,
    jsonb_build_object('status',p_status,'note',coalesce(p_note,'')));
end;
$$;
revoke all on function public.review_report(uuid,public.report_status,text) from public, anon;
grant execute on function public.review_report(uuid,public.report_status,text) to authenticated;

create or replace function public.apply_for_agency(p_name text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare agency_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if char_length(trim(coalesce(p_name,''))) not between 3 and 60 then
    raise exception 'agency name must be 3 to 60 characters';
  end if;
  if exists(select 1 from public.agencies where owner_id=auth.uid() and status in ('pending','approved')) then
    raise exception 'you already own an active agency application';
  end if;
  insert into public.agencies(name,owner_id,status)
  values(trim(p_name),auth.uid(),'pending')
  returning id into agency_id;
  return agency_id;
end;
$$;
revoke all on function public.apply_for_agency(text) from public, anon;
grant execute on function public.apply_for_agency(text) to authenticated;

create or replace function public.review_agency_application(p_agency_id uuid,p_approve boolean,p_note text default '')
returns void
language plpgsql
security definer
set search_path = public
as $$
declare agency_row public.agencies%rowtype;
begin
  if auth.uid() is null or not public.has_staff_role() then raise exception 'staff permission required'; end if;
  select * into agency_row from public.agencies where id=p_agency_id for update;
  if not found or agency_row.status <> 'pending' then raise exception 'pending agency application not found'; end if;

  update public.agencies
  set status=case when p_approve then 'approved'::public.agency_status else 'rejected'::public.agency_status end
  where id=p_agency_id;

  if p_approve then
    insert into public.agency_members(agency_id,user_id,member_role)
    values(p_agency_id,agency_row.owner_id,'manager')
    on conflict(agency_id,user_id) do update set member_role='manager';
    insert into public.user_roles(user_id,role,agency_id,granted_by)
    values(agency_row.owner_id,'agency_manager',p_agency_id,auth.uid())
    on conflict(user_id,role) do update set agency_id=excluded.agency_id,granted_by=excluded.granted_by;
  end if;

  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values(auth.uid(),'agency.application_reviewed','agency',p_agency_id::text,
    jsonb_build_object('approved',p_approve,'note',left(coalesce(p_note,''),1000)));
end;
$$;
revoke all on function public.review_agency_application(uuid,boolean,text) from public, anon;
grant execute on function public.review_agency_application(uuid,boolean,text) to authenticated;

create or replace function public.list_open_reports()
returns setof public.reports
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.has_staff_role() then raise exception 'staff permission required'; end if;
  return query select * from public.reports where status in ('open','reviewing') order by created_at asc limit 200;
end;
$$;
revoke all on function public.list_open_reports() from public, anon;
grant execute on function public.list_open_reports() to authenticated;


create or replace function public.list_pending_agency_applications()
returns table(id uuid,name text,owner_id uuid,created_at timestamptz)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.has_staff_role() then raise exception 'staff permission required'; end if;
  return query
  select a.id,a.name,a.owner_id,a.created_at
  from public.agencies a
  where a.status='pending'
  order by a.created_at asc
  limit 100;
end;
$$;
revoke all on function public.list_pending_agency_applications() from public, anon;
grant execute on function public.list_pending_agency_applications() to authenticated;
