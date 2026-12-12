-- LUMORA migration 008: authoritative server-side Ludo game flow.
-- Ludo positions: -1 = yard, 0..51 = shared track, 52..56 = home lane, 57 = finished.

create or replace function public.start_ludo_game(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_count integer;
  initial_players jsonb := '{}'::jsonb;
  player_row record;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into game_row
  from public.game_sessions
  where id = p_session_id and game_key = 'ludo'
  for update;
  if not found then raise exception 'ludo session not found'; end if;
  if game_row.created_by <> auth.uid() then raise exception 'only the creator can start the game'; end if;
  if game_row.status <> 'waiting' then raise exception 'game cannot be started'; end if;

  select count(*) into player_count
  from public.game_players where session_id = p_session_id;
  if player_count < 2 or player_count > 4 then
    raise exception 'ludo requires two to four players';
  end if;

  for player_row in
    select seat from public.game_players
    where session_id = p_session_id order by seat
  loop
    initial_players := jsonb_set(
      initial_players,
      array[player_row.seat::text],
      jsonb_build_object('tokens', jsonb_build_array(-1, -1, -1, -1)),
      true
    );
  end loop;

  update public.game_sessions
  set status = 'active',
      state = jsonb_build_object(
        'version', 1,
        'turn_seat', 1,
        'dice', null,
        'players', initial_players
      ),
      updated_at = now()
  where id = p_session_id
  returning state into initial_players;

  return initial_players;
end;
$$;
revoke all on function public.start_ludo_game(uuid) from public, anon;
grant execute on function public.start_ludo_game(uuid) to authenticated;

create or replace function public.roll_ludo_dice(p_session_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_seat integer;
  dice_value integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into game_row from public.game_sessions
  where id = p_session_id and game_key = 'ludo'
  for update;
  if not found or game_row.status <> 'active' then raise exception 'ludo game is not active'; end if;

  select seat into player_seat from public.game_players
  where session_id = p_session_id and user_id = auth.uid();
  if not found then raise exception 'not a player in this game'; end if;
  if (game_row.state->>'turn_seat')::integer <> player_seat then
    raise exception 'not your turn';
  end if;
  if game_row.state->'dice' is not null and game_row.state->'dice' <> 'null'::jsonb then
    raise exception 'move the rolled token before rolling again';
  end if;

  dice_value := floor(random() * 6)::integer + 1;
  update public.game_sessions
  set state = jsonb_set(game_row.state, '{dice}', to_jsonb(dice_value), true),
      updated_at = now()
  where id = p_session_id;
  return dice_value;
end;
$$;
revoke all on function public.roll_ludo_dice(uuid) from public, anon;
grant execute on function public.roll_ludo_dice(uuid) to authenticated;

create or replace function public.move_ludo_token(p_session_id uuid, p_token_index integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_seat integer;
  dice_value integer;
  token_position integer;
  new_position integer;
  global_square integer;
  tokens jsonb;
  state_after jsonb;
  opponent_row record;
  opponent_tokens jsonb;
  opponent_position integer;
  token_index integer;
  all_finished boolean;
  next_seat integer;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_token_index is null or p_token_index < 0 or p_token_index > 3 then
    raise exception 'invalid token index';
  end if;

  select * into game_row from public.game_sessions
  where id = p_session_id and game_key = 'ludo'
  for update;
  if not found or game_row.status <> 'active' then raise exception 'ludo game is not active'; end if;

  select seat into player_seat from public.game_players
  where session_id = p_session_id and user_id = auth.uid();
  if not found then raise exception 'not a player in this game'; end if;
  if (game_row.state->>'turn_seat')::integer <> player_seat then raise exception 'not your turn'; end if;

  if game_row.state->'dice' is null or game_row.state->'dice' = 'null'::jsonb then
    raise exception 'roll the dice first';
  end if;
  dice_value := (game_row.state->>'dice')::integer;
  tokens := game_row.state->'players'->player_seat::text->'tokens';
  token_position := (tokens->>p_token_index)::integer;

  if token_position = -1 then
    if dice_value <> 6 then raise exception 'a six is required to leave the yard'; end if;
    new_position := 0;
  else
    new_position := token_position + dice_value;
    if new_position > 57 then raise exception 'move exceeds the finish square'; end if;
  end if;

  state_after := game_row.state;
  state_after := jsonb_set(
    state_after,
    array['players', player_seat::text, 'tokens', p_token_index::text],
    to_jsonb(new_position),
    true
  );

  -- Capture opponents on non-safe shared-track squares.
  if new_position between 0 and 51 then
    global_square := ((player_seat - 1) * 13 + new_position) % 52;
    if global_square not in (0, 8, 13, 21, 26, 34, 39, 47) then
      for opponent_row in
        select seat from public.game_players
        where session_id = p_session_id and seat <> player_seat
      loop
        opponent_tokens := state_after->'players'->opponent_row.seat::text->'tokens';
        for token_index in 0..3 loop
          opponent_position := (opponent_tokens->>token_index)::integer;
          if opponent_position between 0 and 51
             and (((opponent_row.seat - 1) * 13 + opponent_position) % 52) = global_square then
            state_after := jsonb_set(
              state_after,
              array['players', opponent_row.seat::text, 'tokens', token_index::text],
              to_jsonb(-1),
              true
            );
          end if;
        end loop;
      end loop;
    end if;
  end if;

  select bool_and((value::text)::integer = 57)
  into all_finished
  from jsonb_array_elements_text(state_after->'players'->player_seat::text->'tokens') as value;

  if all_finished then
    update public.game_sessions
    set state = jsonb_set(state_after, '{dice}', 'null'::jsonb, true),
        status = 'finished', updated_at = now()
    where id = p_session_id;
    return jsonb_set(state_after, '{dice}', 'null'::jsonb, true);
  end if;

  if dice_value = 6 then
    state_after := jsonb_set(state_after, '{dice}', 'null'::jsonb, true);
  else
    select seat into next_seat
    from public.game_players
    where session_id = p_session_id and seat > player_seat
    order by seat limit 1;
    if next_seat is null then
      select min(seat) into next_seat from public.game_players where session_id = p_session_id;
    end if;
    state_after := jsonb_set(state_after, '{turn_seat}', to_jsonb(next_seat), true);
    state_after := jsonb_set(state_after, '{dice}', 'null'::jsonb, true);
  end if;

  update public.game_sessions
  set state = state_after, updated_at = now()
  where id = p_session_id;
  return state_after;
end;
$$;
revoke all on function public.move_ludo_token(uuid, integer) from public, anon;
grant execute on function public.move_ludo_token(uuid, integer) to authenticated;


create or replace function public.get_ludo_state(p_session_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare state_json jsonb;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.game_players
    where session_id=p_session_id and user_id=auth.uid()
  ) then raise exception 'not a player in this game'; end if;
  select state into state_json from public.game_sessions
  where id=p_session_id and game_key='ludo';
  if not found then raise exception 'ludo session not found'; end if;
  return coalesce(state_json,'{}'::jsonb);
end;
$$;
revoke all on function public.get_ludo_state(uuid) from public, anon;
grant execute on function public.get_ludo_state(uuid) to authenticated;
