-- LUMORA migration 010: server-authoritative Domino double-six engine.
-- Private hands are isolated from other players by RLS.

create table public.domino_private_hands (
  session_id uuid not null references public.game_sessions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  tiles jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (session_id, user_id),
  check (jsonb_typeof(tiles) = 'array')
);
alter table public.domino_private_hands enable row level security;
create policy "players read only their domino hand"
  on public.domino_private_hands for select to authenticated
  using (user_id = auth.uid());
revoke insert, update, delete on public.domino_private_hands from authenticated;

create or replace function public.start_domino_game(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_row record;
  deck jsonb := '[]'::jsonb;
  shuffled jsonb;
  player_count integer;
  hand_size integer;
  cursor_pos integer := 0;
  hand jsonb;
  public_state jsonb;
  tile record;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into game_row from public.game_sessions
  where id = p_session_id and game_key = 'domino'
  for update;
  if not found then raise exception 'domino session not found'; end if;
  if game_row.created_by <> auth.uid() then raise exception 'only creator can start'; end if;
  if game_row.status <> 'waiting' then raise exception 'game cannot be started'; end if;

  select count(*) into player_count from public.game_players where session_id = p_session_id;
  if player_count < 2 or player_count > 4 then raise exception 'domino requires two to four players'; end if;
  hand_size := case when player_count = 2 then 7 else 5 end;

  for tile in select a, b from generate_series(0,6) as x(a) cross join generate_series(a,6) as y(b) loop
    deck := deck || jsonb_build_array(jsonb_build_object('a', tile.a, 'b', tile.b));
  end loop;
  select jsonb_agg(value order by random()) into shuffled
  from jsonb_array_elements(deck);

  delete from public.domino_private_hands where session_id = p_session_id;
  for player_row in
    select user_id, seat from public.game_players
    where session_id = p_session_id order by seat
  loop
    hand := '[]'::jsonb;
    for tile in
      select value from jsonb_array_elements(shuffled)
      with ordinality as d(value, n)
      where n > cursor_pos and n <= cursor_pos + hand_size
    loop
      hand := hand || jsonb_build_array(tile.value);
    end loop;
    cursor_pos := cursor_pos + hand_size;
    insert into public.domino_private_hands(session_id,user_id,tiles)
    values(p_session_id,player_row.user_id,hand);
  end loop;

  public_state := jsonb_build_object(
    'version',1,
    'board','[]'::jsonb,
    'boneyard',28 - cursor_pos,
    'turn_seat',1,
    'pass_count',0,
    'status','active'
  );
  update public.game_sessions
  set status='active', state=public_state, updated_at=now()
  where id=p_session_id;
  return public_state || jsonb_build_object('your_hand',
    (select tiles from public.domino_private_hands where session_id=p_session_id and user_id=auth.uid()));
end;
$$;
revoke all on function public.start_domino_game(uuid) from public, anon;
grant execute on function public.start_domino_game(uuid) to authenticated;

create or replace function public.get_domino_state(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_seat integer;
  hand jsonb;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into game_row from public.game_sessions
  where id=p_session_id and game_key='domino';
  if not found then raise exception 'domino session not found'; end if;
  select seat into player_seat from public.game_players
  where session_id=p_session_id and user_id=auth.uid();
  if not found then raise exception 'not a player'; end if;
  select tiles into hand from public.domino_private_hands
  where session_id=p_session_id and user_id=auth.uid();
  return coalesce(game_row.state,'{}'::jsonb) ||
    jsonb_build_object('your_hand',coalesce(hand,'[]'::jsonb),'your_seat',player_seat);
end;
$$;
revoke all on function public.get_domino_state(uuid) from public, anon;
grant execute on function public.get_domino_state(uuid) to authenticated;

create or replace function public.play_domino_tile(p_session_id uuid,p_tile_index integer,p_side text default 'right',p_flip boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  game_row public.game_sessions%rowtype;
  player_seat integer;
  hand jsonb;
  chosen jsonb;
  board jsonb;
  left_end integer;
  right_end integer;
  a integer;
  b integer;
  placed jsonb;
  next_seat integer;
  remaining jsonb;
  hand_count integer;
  new_state jsonb;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_tile_index is null or p_tile_index < 0 or p_side not in ('left','right') then
    raise exception 'invalid tile move';
  end if;
  select * into game_row from public.game_sessions
  where id=p_session_id and game_key='domino' for update;
  if not found or game_row.status <> 'active' then raise exception 'domino game is not active'; end if;
  select seat into player_seat from public.game_players
  where session_id=p_session_id and user_id=auth.uid();
  if not found then raise exception 'not a player'; end if;
  if player_seat <> (game_row.state->>'turn_seat')::integer then raise exception 'not your turn'; end if;

  select tiles into hand from public.domino_private_hands
  where session_id=p_session_id and user_id=auth.uid() for update;
  if p_tile_index >= jsonb_array_length(hand) then raise exception 'tile index out of range'; end if;
  chosen := hand->p_tile_index;
  a := (chosen->>'a')::integer;
  b := (chosen->>'b')::integer;
  if p_flip then
    placed := jsonb_build_object('a',b,'b',a);
    a := (placed->>'a')::integer;
    b := (placed->>'b')::integer;
  else
    placed := chosen;
  end if;

  board := coalesce(game_row.state->'board','[]'::jsonb);
  if jsonb_array_length(board) = 0 then
    -- First tile may be any double-six tile.
    null;
  else
    left_end := (board->0->>'a')::integer;
    right_end := (board->(jsonb_array_length(board)-1)->>'b')::integer;
    if p_side='right' then
      if a <> right_end then raise exception 'tile does not match right end'; end if;
      board := board || jsonb_build_array(placed);
    else
      if b <> left_end then raise exception 'tile does not match left end'; end if;
      board := jsonb_build_array(placed) || board;
    end if;
  end if;
  if jsonb_array_length(board)=0 then board := jsonb_build_array(placed); end if;

  select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb)
  into remaining
  from jsonb_array_elements(hand) with ordinality
  where ordinality <> p_tile_index + 1;
  update public.domino_private_hands set tiles=remaining,updated_at=now()
  where session_id=p_session_id and user_id=auth.uid();
  hand_count := jsonb_array_length(remaining);

  new_state := jsonb_set(game_row.state,'{board}',board,true);
  new_state := jsonb_set(new_state,'{pass_count}','0'::jsonb,true);
  if hand_count=0 then
    new_state := jsonb_set(new_state,'{status}','"finished"'::jsonb,true);
    update public.game_sessions set status='finished',state=new_state,updated_at=now() where id=p_session_id;
    return new_state || jsonb_build_object('winner_seat',player_seat,'your_hand',remaining);
  end if;

  select seat into next_seat from public.game_players
  where session_id=p_session_id and seat>player_seat order by seat limit 1;
  if next_seat is null then
    select min(seat) into next_seat from public.game_players where session_id=p_session_id;
  end if;
  new_state := jsonb_set(new_state,'{turn_seat}',to_jsonb(next_seat),true);
  update public.game_sessions set state=new_state,updated_at=now() where id=p_session_id;
  return new_state || jsonb_build_object('your_hand',remaining);
end;
$$;
revoke all on function public.play_domino_tile(uuid,integer,text,boolean) from public, anon;
grant execute on function public.play_domino_tile(uuid,integer,text,boolean) to authenticated;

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

  if jsonb_array_length(coalesce(game_row.state->'board','[]'::jsonb)) > 0 and exists (
    select 1 from jsonb_array_elements(hand) h
    where (h.value->>'a')::integer in (
      (game_row.state->'board'->0->>'a')::integer,
      (game_row.state->'board'->(jsonb_array_length(game_row.state->'board')-1)->>'b')::integer
    )
    or (h.value->>'b')::integer in (
      (game_row.state->'board'->0->>'a')::integer,
      (game_row.state->'board'->(jsonb_array_length(game_row.state->'board')-1)->>'b')::integer
    )
  ) then
    raise exception 'you must play a matching tile before drawing';
  end if;

  if coalesce((game_row.state->>'boneyard')::integer,0)>0 then
    -- Deterministic private draw from the undealt set, selected server-side.
    select jsonb_build_object('a',a,'b',b) into tile
    from generate_series(0,6) as x(a) cross join generate_series(a,6) as y(b)
    where not exists (
      select 1 from public.domino_private_hands h
      cross join lateral jsonb_array_elements(h.tiles) t
      where h.session_id=p_session_id
        and least((t.value->>'a')::integer,(t.value->>'b')::integer)=a and greatest((t.value->>'a')::integer,(t.value->>'b')::integer)=b
    )
    and not exists (
      select 1 from jsonb_array_elements(coalesce(game_row.state->'board','[]'::jsonb)) t
      where least((t.value->>'a')::integer,(t.value->>'b')::integer)=a and greatest((t.value->>'a')::integer,(t.value->>'b')::integer)=b
    )
    order by random() limit 1;
    if tile is not null then
      new_hand := hand || jsonb_build_array(tile);
      update public.domino_private_hands set tiles=new_hand,updated_at=now()
      where session_id=p_session_id and user_id=auth.uid();
      new_state := jsonb_set(game_row.state,'{boneyard}',to_jsonb((game_row.state->>'boneyard')::integer-1),true);
      update public.game_sessions set state=new_state,updated_at=now() where id=p_session_id;
      return new_state || jsonb_build_object('your_hand',new_hand);
    end if;
  end if;

  new_state := jsonb_set(game_row.state,'{pass_count}',to_jsonb(coalesce((game_row.state->>'pass_count')::integer,0)+1),true);
  select seat into next_seat from public.game_players
  where session_id=p_session_id and seat>player_seat order by seat limit 1;
  if next_seat is null then select min(seat) into next_seat from public.game_players where session_id=p_session_id; end if;
  new_state := jsonb_set(new_state,'{turn_seat}',to_jsonb(next_seat),true);
  if (new_state->>'pass_count')::integer >= (select count(*) from public.game_players where session_id=p_session_id) then
    new_state := jsonb_set(new_state,'{status}','"blocked"'::jsonb,true);
    update public.game_sessions set status='finished',state=new_state,updated_at=now() where id=p_session_id;
    return new_state || jsonb_build_object('result','blocked');
  end if;
  update public.game_sessions set state=new_state,updated_at=now() where id=p_session_id;
  return new_state || jsonb_build_object('your_hand',hand);
end;
$$;
revoke all on function public.draw_domino_tile(uuid) from public, anon;
grant execute on function public.draw_domino_tile(uuid) to authenticated;
