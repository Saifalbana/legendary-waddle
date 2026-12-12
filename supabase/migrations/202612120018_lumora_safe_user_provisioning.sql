-- LUMORA migration 018: make auth profile provisioning resilient to invalid or duplicate usernames.
-- Apply after migrations 001-017.

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  clean_username text;
  requested_username text;
begin
  requested_username := lower(regexp_replace(
    coalesce(new.raw_user_meta_data->>'username', ''),
    '[^a-zA-Z0-9_]', '', 'g'
  ));

  if char_length(requested_username) < 3 then
    requested_username := 'user_' || substr(replace(new.id::text, '-', ''), 1, 8);
  end if;

  clean_username := left(requested_username, 17) || '_' ||
    substr(replace(new.id::text, '-', ''), 1, 6);

  insert into public.profiles(id, username, display_name)
  values (
    new.id,
    clean_username,
    left(coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'), ''),
                   nullif(trim(new.raw_user_meta_data->>'username'), ''),
                   'عضو لومورا'), 80)
  )
  on conflict (id) do nothing;

  insert into public.user_roles(user_id, role)
  values (new.id, 'user')
  on conflict do nothing;

  insert into public.wallets(user_id, kind, balance)
  values
    (new.id, 'paid_coins', 0),
    (new.id, 'ludo_coins', 100),
    (new.id, 'domino_coins', 100)
  on conflict (user_id, kind) do nothing;

  return new;
end;
$$;
