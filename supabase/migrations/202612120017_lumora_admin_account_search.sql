-- Staff-only account lookup for safe wallet administration.
create or replace function public.admin_search_wallet_targets(p_query text)
returns table(user_id uuid, username text, display_name text, roles text[])
language plpgsql
stable
security definer
set search_path = public
as $$
declare search_term text := trim(coalesce(p_query,''));
begin
  if auth.uid() is null or not public.has_staff_role() then
    raise exception 'staff permission required';
  end if;
  if char_length(search_term) < 2 or char_length(search_term) > 80 then
    raise exception 'search query must be between 2 and 80 characters';
  end if;
  return query
    select p.id, p.username, p.display_name,
      coalesce(array_agg(distinct r.role::text) filter (where r.role is not null), array['user']::text[])
    from public.profiles p
    left join public.user_roles r on r.user_id=p.id
    where p.username ilike '%' || search_term || '%'
       or p.display_name ilike '%' || search_term || '%'
    group by p.id, p.username, p.display_name
    order by p.username
    limit 20;
end;
$$;
revoke all on function public.admin_search_wallet_targets(text) from public, anon;
grant execute on function public.admin_search_wallet_targets(text) to authenticated;
