-- LUMORA migration 014: prevent invalid Domino opening draws.
-- A player with an empty board can legally play any tile and must not draw/pass.
create or replace function public.draw_domino_tile(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_seat integer;
  hand jsonb;
  tile jsonb;
  new_hand jsonb;
  new_state jsonb;
  next_seat integer;
  board jsonb;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into game_row from public.game_sessions
  where id=p_session_id and game_key='domino' for update;
  if not found or game_row.status<>'active' then raise exception 'domino game is not active'; end if;
  select seat into player_seat from public.game_players
  where session_id=p_session_id and user_id=auth.uid();
  if not found then raise exception 'not a player'; end if;
  if player_seat <> (game_row.state->>'turn_seat')::integer then raise exception 'not your turn'; end if;
  select tiles into hand from public.domino_private_hands
  where session_id=p_session_id and user_id=auth.uid() for update;
  if hand is null then raise exception 'player hand not found'; end if;

  board := coalesce(game_row.state->'board','[]'::jsonb);
  if jsonb_array_length(board)=0 then
    raise exception 'play any tile to open the board before drawing';
  end if;

  if exists (
    select 1 from jsonb_array_elements(hand) h
    where (h.value->>'a')::integer in (
      (board->0->>'a')::integer,
      (board->(jsonb_array_length(board)-1)->>'b')::integer
    )
    or (h.value->>'b')::integer in (
      (board->0->>'a')::integer,
      (board->(jsonb_array_length(board)-1)->>'b')::integer
    )
  ) then
    raise exception 'you must play a matching tile before drawing';
  end if;

  if coalesce((game_row.state->>'boneyard')::integer,0)>0 then
    select jsonb_build_object('a',a,'b',b) into tile
    from generate_series(0,6) as x(a)
    cross join generate_series(a,6) as y(b)
    where not exists (
      select 1 from public.domino_private_hands h
      cross join lateral jsonb_array_elements(h.tiles) t
      where h.session_id=p_session_id
        and least((t.value->>'a')::integer,(t.value->>'b')::integer)=a
        and greatest((t.value->>'a')::integer,(t.value->>'b')::integer)=b
    )
    and not exists (
      select 1 from jsonb_array_elements(board) t
      where least((t.value->>'a')::integer,(t.value->>'b')::integer)=a
        and greatest((t.value->>'a')::integer,(t.value->>'b')::integer)=b
    )
    order by random() limit 1;

    if tile is not null then
      new_hand := hand || jsonb_build_array(tile);
      update public.domino_private_hands set tiles=new_hand,updated_at=now()
      where session_id=p_session_id and user_id=auth.uid();
      new_state := jsonb_set(game_row.state,'{boneyard}',
        to_jsonb(greatest((game_row.state->>'boneyard')::integer-1,0)),true);
      update public.game_sessions set state=new_state,updated_at=now() where id=p_session_id;
      return new_state || jsonb_build_object('your_hand',new_hand);
    end if;
  end if;

  new_state := jsonb_set(game_row.state,'{pass_count}',
    to_jsonb(coalesce((game_row.state->>'pass_count')::integer,0)+1),true);
  select seat into next_seat from public.game_players
  where session_id=p_session_id and seat>player_seat order by seat limit 1;
  if next_seat is null then
    select min(seat) into next_seat from public.game_players where session_id=p_session_id;
  end if;
  new_state := jsonb_set(new_state,'{turn_seat}',to_jsonb(next_seat),true);
  if (new_state->>'pass_count')::integer >=
     (select count(*) from public.game_players where session_id=p_session_id) then
    new_state := jsonb_set(new_state,'{status}','"blocked"'::jsonb,true);
    update public.game_sessions set status='finished',state=new_state,updated_at=now()
    where id=p_session_id;
    return new_state || jsonb_build_object('result','blocked');
  end if;
  update public.game_sessions set state=new_state,updated_at=now() where id=p_session_id;
  return new_state || jsonb_build_object('your_hand',hand);
end;
$$;
revoke all on function public.draw_domino_tile(uuid) from public,anon;
grant execute on function public.draw_domino_tile(uuid) to authenticated;
