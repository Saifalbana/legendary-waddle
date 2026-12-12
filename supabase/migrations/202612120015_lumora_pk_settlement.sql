-- LUMORA migration 015: trusted PK battle result settlement.
-- Only a trusted backend may call this after authenticating the final battle result.
create or replace function public.settle_pk_battle(p_battle_id uuid)
returns smallint
language plpgsql
security definer
set search_path = public
as $$
declare
  battle_row public.pk_battles%rowtype;
  resolved_winner smallint;
begin
  if auth.role()<>'service_role' then
    raise exception 'service role required';
  end if;
  if p_battle_id is null then raise exception 'battle id required'; end if;

  select * into battle_row
  from public.pk_battles
  where id=p_battle_id
  for update;
  if not found then raise exception 'battle not found'; end if;

  if battle_row.status='settled' then
    return battle_row.winner_team;
  end if;
  if battle_row.status<>'live' then
    raise exception 'only a live battle can be settled';
  end if;

  resolved_winner := case
    when battle_row.team_a_score>battle_row.team_b_score then 1
    when battle_row.team_b_score>battle_row.team_a_score then 2
    else null
  end;

  update public.pk_battles
  set status='settled',
      winner_team=resolved_winner,
      ends_at=coalesce(ends_at,now()),
      settled_at=now()
  where id=p_battle_id;

  return resolved_winner;
end;
$$;
revoke all on function public.settle_pk_battle(uuid) from public,anon,authenticated;
grant execute on function public.settle_pk_battle(uuid) to service_role;
