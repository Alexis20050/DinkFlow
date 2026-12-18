-- ============================================================================
-- MFGC Pickleball - 0004 Gender & Session Category (Open / Mixed / Men's / Women's)
-- ============================================================================

ALTER TABLE public.players
  ADD COLUMN IF NOT EXISTS gender TEXT NOT NULL DEFAULT 'M'
  CHECK (gender IN ('M', 'F'));

ALTER TABLE public.sessions
  ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'open'
  CHECK (category IN ('open', 'mens', 'womens', 'mixed'));

CREATE OR REPLACE FUNCTION public.create_session(
  p_name TEXT,
  p_format TEXT DEFAULT 'doubles',
  p_is_ranked BOOLEAN DEFAULT false,
  p_matchmaking_mode TEXT DEFAULT 'rotating_doubles',
  p_partner_mode TEXT DEFAULT 'rotating',
  p_target_score INTEGER DEFAULT 11,
  p_win_by_two BOOLEAN DEFAULT true,
  p_score_cap INTEGER DEFAULT NULL,
  p_best_of INTEGER DEFAULT 1,
  p_rest_period_minutes INTEGER DEFAULT 0,
  p_court_count INTEGER DEFAULT 2,
  p_player_ids UUID[] DEFAULT ARRAY[]::UUID[],
  p_category TEXT DEFAULT 'open'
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
    name, format, category, is_ranked, matchmaking_mode, partner_mode,
    target_score, win_by_two, score_cap, best_of, rest_period_minutes
  ) VALUES (
    trim(p_name), p_format, COALESCE(p_category, 'open'), p_is_ranked,
    p_matchmaking_mode, p_partner_mode, p_target_score, p_win_by_two,
    p_score_cap, p_best_of, p_rest_period_minutes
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
  VALUES (v_uid, 'create_session', 'session', v_session_id, jsonb_build_object('courts', p_court_count, 'category', p_category));

  RETURN v_session_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_session(TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER, BOOLEAN, INTEGER, INTEGER, INTEGER, INTEGER, UUID[], TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_session(TEXT, TEXT, BOOLEAN, TEXT, TEXT, INTEGER, BOOLEAN, INTEGER, INTEGER, INTEGER, INTEGER, UUID[], TEXT) TO authenticated;
