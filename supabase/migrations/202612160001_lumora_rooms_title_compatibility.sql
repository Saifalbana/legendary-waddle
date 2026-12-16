-- LUMORA migration 021: align deployed room schema with the client contract.
-- Safe for existing installations: preserve existing room names where available.
alter table public.rooms add column if not exists title text;

do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='rooms' and column_name='room_name'
  ) then
    execute $q$
      update public.rooms
      set title = coalesce(nullif(trim(title), ''), nullif(trim(room_name), ''), 'غرفة')
      where title is null or trim(title) = ''
    $q$;
  elsif exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='rooms' and column_name='name'
  ) then
    execute $q$
      update public.rooms
      set title = coalesce(nullif(trim(title), ''), nullif(trim(name), ''), 'غرفة')
      where title is null or trim(title) = ''
    $q$;
  else
    update public.rooms set title='غرفة' where title is null or trim(title)='';
  end if;
end
$$;

alter table public.rooms alter column title set default 'غرفة';
alter table public.rooms alter column title set not null;
