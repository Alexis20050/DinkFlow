-- ============================================================================
-- MFGC Pickleball - 0003 Atomic RPC Business Functions
-- All privileged mutations run inside SECURITY DEFINER transactions with
-- restricted search_path, explicit organizer verification, and row locking.
-- ============================================================================

-- Internal guard used by every RPC
CREATE OR REPLACE FUNCTION public.require_organizer()
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.is_organizer() THEN
    RAISE EXCEPTION 'Unauthorized: organizer access required.' USING ERRCODE = '42501';
  END IF;
  RETURN v_uid;
END;
$$;

-- ----------------------------------------------------------------------------
-- 1. Create Session (with dynamic courts and initial players)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_session(
  p_name TEXT,
  p_format TEXT DEFAULT 'doubles',
  p_is_ranked BOOLEAN DEFAULT true,
  p_matchmaking_mode TEXT DEFAULT 'rotating_doubles',
  p_partner_mode TEXT DEFAULT 'rotating',
  p_target_score INTEGER DEFAULT 11,
  p_win_by_two BOOLEAN DEFAULT true,
  p_score_cap INTEGER DEFAULT NULL,
  p_best_of INTEGER DEFAULT 1,
  p_rest_period_minutes INTEGER DEFAULT 0,
  p_court_count INTEGER DEFAULT 2,
  p_player_ids UUID[] DEFAULT ARRAY[]::UUID[]
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID;
  v_session_id UUID;
  v_i INTEGER;
  v_pid UUID;
BEGIN
  v_uid := public.require_organizer();

  IF p_court_count < 1 THEN
    RAISE EXCEPTION 'At least 1 court is required.';
  END IF;

  INSERT INTO public.sessions (
    name, format, is_ranked, matchmaking_mode, partner_mode,
    target_score, win_by_two, score_cap, best_of, rest_period_minutes
  ) VALUES (
    trim(p_name), p_format, p_is_ranked, p_matchmaking_mode, p_partner_mode,
    p_target_score, p_win_by_two, p_score_cap, p_best_of, p_rest_period_minutes
  )
  RETURNING id INTO v_session_id;

  FOR v_i IN 1..p_court_count LOOP
    INSERT INTO public.courts (session_id, court_number, name, status)
    VALUES (v_session_id, v_i, 'Court ' || v_i, 'available');
  END LOOP;

  IF p_player_ids IS NOT NULL THEN
    FOREACH v_pid IN ARRAY p_player_ids LOOP
      INSERT INTO public.session_players (session_id, player_id, status)
      VALUES (v_session_id, v_pid, 'available')
      ON CONFLICT (session_id, player_id) DO NOTHING;
    END LOOP;
  END IF;

  INSERT INTO public.audit_logs (actor_user_id, action, entity_type, entity_id, payload)
  VALUES (v_uid, 'create_session', 'session', v_session_id, jsonb_build_object('courts', p_court_count));

  RETURN v_session_id;
END;
$$;

-- ----------------------------------------------------------------------------
-- 2. Add Player to Ongoing Session & Update Availability
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.add_session_player(
  p_session_id UUID,
  p_player_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.require_organizer();

  INSERT INTO public.session_players (session_id, player_id, status, waiting_since)
  VALUES (p_session_id, p_player_id, 'available', now())
  ON CONFLICT (session_id, player_id)
  DO UPDATE SET
    status = CASE
      WHEN public.session_players.status = 'left_session' THEN 'available'
      ELSE public.session_players.status
    END,
    left_at = NULL,
    waiting_since = now();
END;
$$;

CREATE OR REPLACE FUNCTION public.update_player_availability(
  p_session_id UUID,
  p_player_id UUID,
  p_status TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.require_organizer();

  IF p_status NOT IN ('available', 'waiting', 'resting', 'left_session') THEN
    RAISE EXCEPTION 'Invalid availability status: %', p_status;
  END IF;

  UPDATE public.session_players
  SET
    status = p_status,
    left_at = CASE WHEN p_status = 'left_session' THEN now() ELSE NULL END,
    waiting_since = CASE WHEN p_status IN ('available', 'waiting') THEN now() ELSE waiting_since END
  WHERE session_id = p_session_id
    AND player_id = p_player_id;
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. Assign Court & Start Match (with row locking to prevent double assignment)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.assign_court(
  p_session_id UUID,
  p_court_id UUID,
  p_format TEXT,
  p_is_ranked BOOLEAN,
  p_target_score INTEGER,
  p_win_by_two BOOLEAN,
  p_score_cap INTEGER,
  p_best_of INTEGER,
  p_team_a_player_ids UUID[],
  p_team_b_player_ids UUID[],
  p_start_immediately BOOLEAN DEFAULT true,
  p_tournament_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_court RECORD;
  v_match_id UUID;
  v_all_players UUID[];
  v_pid UUID;
  v_busy_count INTEGER;
  v_slot INTEGER;
  v_rating INTEGER;
BEGIN
  PERFORM public.require_organizer();

  v_all_players := p_team_a_player_ids || p_team_b_player_ids;

  IF p_format = 'singles' AND (array_length(p_team_a_player_ids, 1) <> 1 OR array_length(p_team_b_player_ids, 1) <> 1) THEN
    RAISE EXCEPTION 'Singles match requires exactly 1 player per side.';
  END IF;
  IF p_format = 'doubles' AND (array_length(p_team_a_player_ids, 1) <> 2 OR array_length(p_team_b_player_ids, 1) <> 2) THEN
    RAISE EXCEPTION 'Doubles match requires exactly 2 players per side.';
  END IF;

  -- Check duplicate player in same match
  IF (SELECT count(DISTINCT x) FROM unnest(v_all_players) x) <> array_length(v_all_players, 1) THEN
    RAISE EXCEPTION 'A player cannot appear twice in the same match.';
  END IF;

  -- Lock court
  SELECT * INTO v_court FROM public.courts WHERE id = p_court_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Court not found.';
  END IF;
  IF v_court.status <> 'available' THEN
    RAISE EXCEPTION 'Court % is not available (current status: %).', v_court.name, v_court.status;
  END IF;

  -- Verify no player is already in an active (reserved / in_progress) match
  SELECT count(*) INTO v_busy_count
  FROM public.match_participants mp
  JOIN public.matches m ON m.id = mp.match_id
  WHERE mp.player_id = ANY(v_all_players)
    AND m.status IN ('reserved', 'in_progress');

  IF v_busy_count > 0 THEN
    RAISE EXCEPTION 'One or more selected players are already assigned to an active match.';
  END IF;

  INSERT INTO public.matches (
    session_id, tournament_id, court_id, format, is_ranked,
    status, target_score, win_by_two, score_cap, best_of,
    started_at
  ) VALUES (
    p_session_id, p_tournament_id, p_court_id, p_format, p_is_ranked,
    CASE WHEN p_start_immediately THEN 'in_progress' ELSE 'reserved' END,
    p_target_score, p_win_by_two, p_score_cap, p_best_of,
    CASE WHEN p_start_immediately THEN now() ELSE NULL END
  )
  RETURNING id INTO v_match_id;

  -- Insert Side A
  v_slot := 1;
  FOREACH v_pid IN ARRAY p_team_a_player_ids LOOP
    SELECT rating INTO v_rating FROM public.player_ratings WHERE player_id = v_pid AND format = p_format;
    INSERT INTO public.match_participants (match_id, player_id, side, slot, rating_before)
    VALUES (v_match_id, v_pid, 'A', v_slot, COALESCE(v_rating, 1200));
    v_slot := v_slot + 1;
  END LOOP;

  -- Insert Side B
  v_slot := 1;
  FOREACH v_pid IN ARRAY p_team_b_player_ids LOOP
    SELECT rating INTO v_rating FROM public.player_ratings WHERE player_id = v_pid AND format = p_format;
    INSERT INTO public.match_participants (match_id, player_id, side, slot, rating_before)
    VALUES (v_match_id, v_pid, 'B', v_slot, COALESCE(v_rating, 1200));
    v_slot := v_slot + 1;
  END LOOP;

  -- Update court
  UPDATE public.courts
  SET status = CASE WHEN p_start_immediately THEN 'in_progress' ELSE 'reserved' END,
      current_match_id = v_match_id
  WHERE id = p_court_id;

  -- Update session players to playing
  IF p_session_id IS NOT NULL THEN
    UPDATE public.session_players
    SET status = 'playing'
    WHERE session_id = p_session_id
      AND player_id = ANY(v_all_players);
  END IF;

  RETURN v_match_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.start_match(p_match_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_match RECORD;
BEGIN
  PERFORM public.require_organizer();

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Match not found.';
  END IF;
  IF v_match.status NOT IN ('pending', 'reserved') THEN
    RAISE EXCEPTION 'Match cannot be started from status %.', v_match.status;
  END IF;

  UPDATE public.matches
  SET status = 'in_progress', started_at = now()
  WHERE id = p_match_id;

  IF v_match.court_id IS NOT NULL THEN
    UPDATE public.courts
    SET status = 'in_progress', current_match_id = p_match_id
    WHERE id = v_match.court_id;
  END IF;

  IF v_match.session_id IS NOT NULL THEN
    UPDATE public.session_players
    SET status = 'playing'
    WHERE session_id = v_match.session_id
      AND player_id IN (SELECT player_id FROM public.match_participants WHERE match_id = p_match_id);
  END IF;
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Elo Calculation & Recalculation
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.apply_match_elo(p_match_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_match RECORD;
  v_settings RECORD;
  v_avg_a NUMERIC;
  v_avg_b NUMERIC;
  v_expected_a NUMERIC;
  v_expected_b NUMERIC;
  v_actual_a NUMERIC;
  v_actual_b NUMERIC;
  v_part RECORD;
  v_pr RECORD;
  v_k INTEGER;
  v_delta INTEGER;
  v_new_rating INTEGER;
BEGIN
  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id;
  IF NOT FOUND OR NOT v_match.is_ranked OR v_match.status <> 'completed' OR v_match.winner_side IS NULL THEN
    RETURN;
  END IF;

  -- Guard against duplicate Elo application
  IF EXISTS (SELECT 1 FROM public.rating_history WHERE match_id = p_match_id) THEN
    RETURN;
  END IF;

  SELECT * INTO v_settings FROM public.app_settings WHERE id = 1;

  SELECT avg(pr.rating) INTO v_avg_a
  FROM public.match_participants mp
  JOIN public.player_ratings pr ON pr.player_id = mp.player_id AND pr.format = v_match.format
  WHERE mp.match_id = p_match_id AND mp.side = 'A';

  SELECT avg(pr.rating) INTO v_avg_b
  FROM public.match_participants mp
  JOIN public.player_ratings pr ON pr.player_id = mp.player_id AND pr.format = v_match.format
  WHERE mp.match_id = p_match_id AND mp.side = 'B';

  v_expected_a := 1.0 / (1.0 + power(10.0, (v_avg_b - v_avg_a) / 400.0));
  v_expected_b := 1.0 - v_expected_a;

  v_actual_a := CASE WHEN v_match.winner_side = 'A' THEN 1.0 ELSE 0.0 END;
  v_actual_b := 1.0 - v_actual_a;

  FOR v_part IN
    SELECT mp.player_id, mp.side
    FROM public.match_participants mp
    WHERE mp.match_id = p_match_id
  LOOP
    SELECT * INTO v_pr
    FROM public.player_ratings
    WHERE player_id = v_part.player_id AND format = v_match.format
    FOR UPDATE;

    v_k := CASE
      WHEN v_pr.ranked_matches_played < v_settings.placement_matches THEN v_settings.provisional_k_factor
      ELSE v_settings.standard_k_factor
    END;

    IF v_part.side = 'A' THEN
      v_delta := round(v_k * (v_actual_a - v_expected_a))::INTEGER;
    ELSE
      v_delta := round(v_k * (v_actual_b - v_expected_b))::INTEGER;
    END IF;

    v_new_rating := GREATEST(100, v_pr.rating + v_delta);

    INSERT INTO public.rating_history (
      match_id, player_id, format, previous_rating, rating_change,
      new_rating, k_factor, algorithm_version
    ) VALUES (
      p_match_id, v_part.player_id, v_match.format, v_pr.rating, v_delta,
      v_new_rating, v_k, v_settings.elo_algorithm_version
    );

    UPDATE public.player_ratings
    SET
      rating = v_new_rating,
      highest_rating = GREATEST(highest_rating, v_new_rating),
      ranked_matches_played = ranked_matches_played + 1
    WHERE id = v_pr.id;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.recalculate_ratings(p_format TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID;
  v_start_rating INTEGER;
  v_m RECORD;
BEGIN
  v_uid := public.require_organizer();

  IF p_format NOT IN ('singles', 'doubles') THEN
    RAISE EXCEPTION 'Invalid format %', p_format;
  END IF;

  SELECT starting_rating INTO v_start_rating FROM public.app_settings WHERE id = 1;
  v_start_rating := COALESCE(v_start_rating, 1200);

  DELETE FROM public.rating_history WHERE format = p_format;

  UPDATE public.player_ratings
  SET rating = v_start_rating,
      highest_rating = v_start_rating,
      ranked_matches_played = 0
  WHERE format = p_format;

  FOR v_m IN
    SELECT id
    FROM public.matches
    WHERE format = p_format
      AND is_ranked = true
      AND status = 'completed'
      AND winner_side IS NOT NULL
    ORDER BY COALESCE(completed_at, created_at) ASC, created_at ASC
  LOOP
    PERFORM public.apply_match_elo(v_m.id);
  END LOOP;

  INSERT INTO public.audit_logs (actor_user_id, action, entity_type, payload)
  VALUES (v_uid, 'recalculate_ratings', 'player_ratings', jsonb_build_object('format', p_format));
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. Complete Match (Atomic & Idempotent) & Cancel Match
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.complete_match(
  p_match_id UUID,
  p_games JSONB, -- e.g. [{"game_number": 1, "team_a_score": 11, "team_b_score": 7}]
  p_status TEXT DEFAULT 'completed',
  p_winner_side TEXT DEFAULT NULL,
  p_walkover_counts BOOLEAN DEFAULT false,
  p_idempotency_key UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID;
  v_match RECORD;
  v_existing RECORD;
  v_game JSONB;
  v_a_wins INTEGER := 0;
  v_b_wins INTEGER := 0;
  v_total_a INTEGER := 0;
  v_total_b INTEGER := 0;
  v_g_winner TEXT;
  v_final_winner TEXT;
  v_participant_ids UUID[];
BEGIN
  v_uid := public.require_organizer();

  -- Idempotency check
  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_existing FROM public.matches WHERE idempotency_key = p_idempotency_key;
    IF FOUND THEN
      RETURN jsonb_build_object('match_id', v_existing.id, 'status', v_existing.status, 'idempotent_replay', true);
    END IF;
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Match not found.';
  END IF;

  IF v_match.status IN ('completed', 'walkover', 'forfeit', 'cancelled') THEN
    RAISE EXCEPTION 'Match is already finalized with status %.', v_match.status;
  END IF;

  IF p_status NOT IN ('completed', 'walkover', 'forfeit') THEN
    RAISE EXCEPTION 'Invalid completion status: %', p_status;
  END IF;

  DELETE FROM public.match_games WHERE match_id = p_match_id;

  IF p_status = 'completed' THEN
    IF p_games IS NULL OR jsonb_array_length(p_games) = 0 THEN
      RAISE EXCEPTION 'At least one game score is required.';
    END IF;

    FOR v_game IN SELECT * FROM jsonb_array_elements(p_games) LOOP
      v_total_a := v_total_a + (v_game->>'team_a_score')::INTEGER;
      v_total_b := v_total_b + (v_game->>'team_b_score')::INTEGER;

      IF (v_game->>'team_a_score')::INTEGER > (v_game->>'team_b_score')::INTEGER THEN
        v_g_winner := 'A';
        v_a_wins := v_a_wins + 1;
      ELSIF (v_game->>'team_b_score')::INTEGER > (v_game->>'team_a_score')::INTEGER THEN
        v_g_winner := 'B';
        v_b_wins := v_b_wins + 1;
      ELSE
        RAISE EXCEPTION 'A game cannot end in a tie.';
      END IF;

      INSERT INTO public.match_games (match_id, game_number, team_a_score, team_b_score, winner_side)
      VALUES (
        p_match_id,
        (v_game->>'game_number')::INTEGER,
        (v_game->>'team_a_score')::INTEGER,
        (v_game->>'team_b_score')::INTEGER,
        v_g_winner
      );
    END LOOP;

    v_final_winner := CASE WHEN v_a_wins > v_b_wins THEN 'A' ELSE 'B' END;
  ELSE
    IF p_winner_side NOT IN ('A', 'B') THEN
      RAISE EXCEPTION 'Winner side (A or B) is required for walkover/forfeit.';
    END IF;
    v_final_winner := p_winner_side;
  END IF;

  UPDATE public.matches
  SET
    status = p_status,
    winner_side = v_final_winner,
    team_a_score = CASE WHEN jsonb_array_length(COALESCE(p_games, '[]'::jsonb)) = 1 THEN (p_games->0->>'team_a_score')::INTEGER ELSE v_a_wins END,
    team_b_score = CASE WHEN jsonb_array_length(COALESCE(p_games, '[]'::jsonb)) = 1 THEN (p_games->0->>'team_b_score')::INTEGER ELSE v_b_wins END,
    walkover_counts_for_stats = p_walkover_counts,
    idempotency_key = p_idempotency_key,
    completed_at = now()
  WHERE id = p_match_id;

  -- Release court
  IF v_match.court_id IS NOT NULL THEN
    UPDATE public.courts
    SET status = 'available', current_match_id = NULL
    WHERE id = v_match.court_id AND current_match_id = p_match_id;
  END IF;

  -- Update session players
  IF v_match.session_id IS NOT NULL THEN
    SELECT array_agg(player_id) INTO v_participant_ids
    FROM public.match_participants WHERE match_id = p_match_id;

    -- Reset consecutive games for waiting/available players who sat out this match
    UPDATE public.session_players
    SET consecutive_games = 0
    WHERE session_id = v_match.session_id
      AND status IN ('available', 'waiting')
      AND NOT (player_id = ANY(v_participant_ids));

    UPDATE public.session_players
    SET status = 'available',
        waiting_since = now(),
        last_played_at = now(),
        games_played = games_played + 1,
        consecutive_games = consecutive_games + 1
    WHERE session_id = v_match.session_id
      AND player_id = ANY(v_participant_ids)
      AND status <> 'left_session';
  END IF;

  -- Apply Elo if ranked and completed
  IF v_match.is_ranked AND p_status = 'completed' THEN
    PERFORM public.apply_match_elo(p_match_id);
  END IF;

  -- Advance tournament bracket if applicable
  IF v_match.tournament_id IS NOT NULL THEN
    PERFORM public.advance_bracket(p_match_id);
  END IF;

  INSERT INTO public.audit_logs (actor_user_id, action, entity_type, entity_id, payload)
  VALUES (v_uid, 'complete_match', 'match', p_match_id, jsonb_build_object('status', p_status, 'winner', v_final_winner));

  RETURN jsonb_build_object('match_id', p_match_id, 'status', p_status, 'winner_side', v_final_winner, 'idempotent_replay', false);
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_match(
  p_match_id UUID,
  p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID;
  v_match RECORD;
BEGIN
  v_uid := public.require_organizer();

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Match not found.';
  END IF;
  IF v_match.status IN ('completed', 'walkover', 'forfeit', 'cancelled') THEN
    RAISE EXCEPTION 'Cannot cancel a match with status %.', v_match.status;
  END IF;

  UPDATE public.matches
  SET status = 'cancelled', cancelled_at = now(), notes = COALESCE(p_reason, notes)
  WHERE id = p_match_id;

  IF v_match.court_id IS NOT NULL THEN
    UPDATE public.courts
    SET status = 'available', current_match_id = NULL
    WHERE id = v_match.court_id AND current_match_id = p_match_id;
  END IF;

  IF v_match.session_id IS NOT NULL THEN
    UPDATE public.session_players
    SET status = 'available'
    WHERE session_id = v_match.session_id
      AND player_id IN (SELECT player_id FROM public.match_participants WHERE match_id = p_match_id)
      AND status = 'playing';
  END IF;

  INSERT INTO public.audit_logs (actor_user_id, action, entity_type, entity_id, payload)
  VALUES (v_uid, 'cancel_match', 'match', p_match_id, jsonb_build_object('reason', p_reason));
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. Historical Match Correction (with Downstream Bracket Guard)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.correct_match_result(
  p_match_id UUID,
  p_games JSONB,
  p_force_downstream BOOLEAN DEFAULT false
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID;
  v_match RECORD;
  v_be RECORD;
  v_downstream RECORD;
  v_game JSONB;
  v_a_wins INTEGER := 0;
  v_b_wins INTEGER := 0;
  v_g_winner TEXT;
  v_new_winner TEXT;
BEGIN
  v_uid := public.require_organizer();

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Match not found.';
  END IF;
  IF v_match.status <> 'completed' THEN
    RAISE EXCEPTION 'Only completed matches can be corrected.';
  END IF;

  -- Check downstream tournament match if applicable
  SELECT * INTO v_be FROM public.bracket_entries WHERE match_id = p_match_id;
  IF FOUND AND v_be.next_bracket_entry_id IS NOT NULL THEN
    SELECT be.*, m.status AS match_status
    INTO v_downstream
    FROM public.bracket_entries be
    LEFT JOIN public.matches m ON m.id = be.match_id
    WHERE be.id = v_be.next_bracket_entry_id;

    IF FOUND AND v_downstream.match_status IN ('in_progress', 'completed', 'walkover', 'forfeit') AND NOT p_force_downstream THEN
      RAISE EXCEPTION 'Downstream tournament match has already started or completed. Explicit administrative resolution is required.';
    END IF;
  END IF;

  DELETE FROM public.match_games WHERE match_id = p_match_id;

  FOR v_game IN SELECT * FROM jsonb_array_elements(p_games) LOOP
    IF (v_game->>'team_a_score')::INTEGER > (v_game->>'team_b_score')::INTEGER THEN
      v_g_winner := 'A';
      v_a_wins := v_a_wins + 1;
    ELSIF (v_game->>'team_b_score')::INTEGER > (v_game->>'team_a_score')::INTEGER THEN
      v_g_winner := 'B';
      v_b_wins := v_b_wins + 1;
    ELSE
      RAISE EXCEPTION 'A game cannot end in a tie.';
    END IF;

    INSERT INTO public.match_games (match_id, game_number, team_a_score, team_b_score, winner_side)
    VALUES (
      p_match_id,
      (v_game->>'game_number')::INTEGER,
      (v_game->>'team_a_score')::INTEGER,
      (v_game->>'team_b_score')::INTEGER,
      v_g_winner
    );
  END LOOP;

  v_new_winner := CASE WHEN v_a_wins > v_b_wins THEN 'A' ELSE 'B' END;

  UPDATE public.matches
  SET
    winner_side = v_new_winner,
    team_a_score = CASE WHEN jsonb_array_length(p_games) = 1 THEN (p_games->0->>'team_a_score')::INTEGER ELSE v_a_wins END,
    team_b_score = CASE WHEN jsonb_array_length(p_games) = 1 THEN (p_games->0->>'team_b_score')::INTEGER ELSE v_b_wins END
  WHERE id = p_match_id;

  IF v_match.is_ranked THEN
    PERFORM public.recalculate_ratings(v_match.format);
  END IF;

  IF v_match.tournament_id IS NOT NULL THEN
    PERFORM public.advance_bracket(p_match_id);
  END IF;

  INSERT INTO public.audit_logs (actor_user_id, action, entity_type, entity_id, payload)
  VALUES (v_uid, 'correct_match_result', 'match', p_match_id, jsonb_build_object('new_winner', v_new_winner));
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. End Session & Bracket Advancement Stub (extended in Phase 6)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.end_session(p_session_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID;
  v_active_matches INTEGER;
BEGIN
  v_uid := public.require_organizer();

  SELECT count(*) INTO v_active_matches
  FROM public.matches
  WHERE session_id = p_session_id AND status IN ('in_progress', 'reserved');

  IF v_active_matches > 0 THEN
    RAISE EXCEPTION 'Complete or cancel all active matches before ending the session.';
  END IF;

  UPDATE public.sessions
  SET status = 'completed', ended_at = now()
  WHERE id = p_session_id;

  UPDATE public.courts
  SET status = 'unavailable', current_match_id = NULL
  WHERE session_id = p_session_id;

  INSERT INTO public.audit_logs (actor_user_id, action, entity_type, entity_id)
  VALUES (v_uid, 'end_session', 'session', p_session_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.advance_bracket(p_match_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_match RECORD;
  v_be RECORD;
  v_winner_team_id UUID;
  v_loser_team_id UUID;
BEGIN
  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id;
  IF NOT FOUND OR v_match.winner_side IS NULL THEN
    RETURN;
  END IF;

  SELECT * INTO v_be FROM public.bracket_entries WHERE match_id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_winner_team_id := CASE WHEN v_match.winner_side = 'A' THEN v_be.team_a_id ELSE v_be.team_b_id END;
  v_loser_team_id := CASE WHEN v_match.winner_side = 'A' THEN v_be.team_b_id ELSE v_be.team_a_id END;

  UPDATE public.bracket_entries
  SET winner_team_id = v_winner_team_id
  WHERE id = v_be.id;

  IF v_be.next_bracket_entry_id IS NOT NULL THEN
    IF v_be.next_slot = 'A' THEN
      UPDATE public.bracket_entries SET team_a_id = v_winner_team_id WHERE id = v_be.next_bracket_entry_id;
    ELSIF v_be.next_slot = 'B' THEN
      UPDATE public.bracket_entries SET team_b_id = v_winner_team_id WHERE id = v_be.next_bracket_entry_id;
    END IF;
  ELSIF NOT v_be.is_third_place THEN
    -- Final match: set tournament champion
    UPDATE public.tournaments
    SET champion_team_id = v_winner_team_id, status = 'completed'
    WHERE id = v_be.tournament_id;
  END IF;
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. Leaderboard & Player Statistics RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_leaderboard(
  p_format TEXT DEFAULT 'doubles',
  p_period TEXT DEFAULT 'all_time', -- 'all_time' | 'monthly' | 'session'
  p_session_id UUID DEFAULT NULL,
  p_min_matches INTEGER DEFAULT 0
)
RETURNS TABLE (
  player_id UUID,
  full_name TEXT,
  nickname TEXT,
  rating INTEGER,
  highest_rating INTEGER,
  ranked_matches_played INTEGER,
  matches_played BIGINT,
  wins BIGINT,
  losses BIGINT,
  win_percentage NUMERIC,
  recent_form TEXT,
  current_streak INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM public.require_organizer();

  RETURN QUERY
  WITH eligible_matches AS (
    SELECT m.id, m.winner_side, m.completed_at, mp.player_id, mp.side
    FROM public.matches m
    JOIN public.match_participants mp ON mp.match_id = m.id
    WHERE m.format = p_format
      AND (m.status = 'completed' OR (m.status IN ('walkover', 'forfeit') AND m.walkover_counts_for_stats = true))
      AND (p_period <> 'monthly' OR m.completed_at >= date_trunc('month', now() AT TIME ZONE 'Asia/Manila') AT TIME ZONE 'Asia/Manila')
      AND (p_period <> 'session' OR m.session_id = p_session_id)
  ),
  agg AS (
    SELECT
      em.player_id,
      count(*) AS matches_played,
      count(*) FILTER (WHERE em.side = em.winner_side) AS wins,
      count(*) FILTER (WHERE em.side <> em.winner_side) AS losses,
      string_agg(CASE WHEN em.side = em.winner_side THEN 'W' ELSE 'L' END, '' ORDER BY em.completed_at DESC) AS form_str
    FROM eligible_matches em
    GROUP BY em.player_id
  )
  SELECT
    p.id,
    p.full_name,
    p.nickname,
    pr.rating,
    pr.highest_rating,
    pr.ranked_matches_played,
    COALESCE(a.matches_played, 0),
    COALESCE(a.wins, 0),
    COALESCE(a.losses, 0),
    CASE WHEN COALESCE(a.matches_played, 0) = 0 THEN 0.0
         ELSE round((COALESCE(a.wins, 0)::NUMERIC / a.matches_played) * 100, 1)
    END,
    COALESCE(left(a.form_str, 5), ''),
    CASE
      WHEN a.form_str IS NULL THEN 0
      WHEN left(a.form_str, 1) = 'W' THEN length(substring(a.form_str FROM '^W+'))
      ELSE 0
    END
  FROM public.players p
  JOIN public.player_ratings pr ON pr.player_id = p.id AND pr.format = p_format
  LEFT JOIN agg a ON a.player_id = p.id
  WHERE p.is_archived = false
    AND COALESCE(a.matches_played, 0) >= p_min_matches
  ORDER BY pr.rating DESC, COALESCE(a.wins, 0) DESC, p.full_name ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_player_statistics(p_player_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_result JSONB;
BEGIN
  PERFORM public.require_organizer();

  SELECT jsonb_build_object(
    'player_id', p.id,
    'full_name', p.full_name,
    'singles_rating', (SELECT rating FROM public.player_ratings WHERE player_id = p.id AND format = 'singles'),
    'doubles_rating', (SELECT rating FROM public.player_ratings WHERE player_id = p.id AND format = 'doubles'),
    'total_matches', (
      SELECT count(*)
      FROM public.match_participants mp
      JOIN public.matches m ON m.id = mp.match_id
      WHERE mp.player_id = p.id AND m.status = 'completed'
    ),
    'wins', (
      SELECT count(*)
      FROM public.match_participants mp
      JOIN public.matches m ON m.id = mp.match_id
      WHERE mp.player_id = p.id AND m.status = 'completed' AND mp.side = m.winner_side
    ),
    'losses', (
      SELECT count(*)
      FROM public.match_participants mp
      JOIN public.matches m ON m.id = mp.match_id
      WHERE mp.player_id = p.id AND m.status = 'completed' AND mp.side <> m.winner_side
    )
  ) INTO v_result
  FROM public.players p
  WHERE p.id = p_player_id;

  RETURN COALESCE(v_result, '{}'::jsonb);
END;
$$;

-- Restrict RPC execution to authenticated users only
REVOKE ALL ON FUNCTION public.require_organizer() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_session(TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER, BOOLEAN, INTEGER, INTEGER, INTEGER, INTEGER, UUID[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_session_player(UUID, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.update_player_availability(UUID, UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.assign_court(UUID, UUID, TEXT, BOOLEAN, INTEGER, BOOLEAN, INTEGER, INTEGER, UUID[], UUID[], BOOLEAN, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.start_match(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.apply_match_elo(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.recalculate_ratings(TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_match(UUID, JSONB, TEXT, TEXT, BOOLEAN, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_match(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.correct_match_result(UUID, JSONB, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.end_session(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.advance_bracket(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_leaderboard(TEXT, TEXT, UUID, INTEGER) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_player_statistics(UUID) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_session(TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER, BOOLEAN, INTEGER, INTEGER, INTEGER, INTEGER, UUID[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_session_player(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_player_availability(UUID, UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.assign_court(UUID, UUID, TEXT, BOOLEAN, INTEGER, BOOLEAN, INTEGER, INTEGER, UUID[], UUID[], BOOLEAN, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.start_match(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.recalculate_ratings(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_match(UUID, JSONB, TEXT, TEXT, BOOLEAN, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_match(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.correct_match_result(UUID, JSONB, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.end_session(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_leaderboard(TEXT, TEXT, UUID, INTEGER) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_player_statistics(UUID) TO authenticated;
