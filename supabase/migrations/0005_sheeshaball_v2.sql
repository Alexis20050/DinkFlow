-- ============================================================================
-- Sheeshaball 2.0 - 0005 Schema Parity, Court Tiers, Duo Locks, Fees & QR Join
-- ============================================================================

-- 1. Fix CHECK constraints on sessions.matchmaking_mode and tournaments.format
ALTER TABLE public.sessions
  DROP CONSTRAINT IF EXISTS sessions_matchmaking_mode_check;

ALTER TABLE public.sessions
  ADD CONSTRAINT sessions_matchmaking_mode_check
  CHECK (matchmaking_mode IN (
    'random', 'balanced', 'rotating_doubles', 'paddle_stack',
    'winners_stay', 'king_of_court', 'manual'
  ));

ALTER TABLE public.tournaments
  DROP CONSTRAINT IF EXISTS tournaments_format_check;

ALTER TABLE public.tournaments
  ADD CONSTRAINT tournaments_format_check
  CHECK (format IN (
    'single_elimination', 'double_elimination', 'round_robin',
    'rotating_round_robin', 'king_of_court'
  ));

-- 2. Bracket columns for Double Elimination parity
ALTER TABLE public.bracket_entries
  ADD COLUMN IF NOT EXISTS bracket_side TEXT NOT NULL DEFAULT 'winners'
    CHECK (bracket_side IN ('winners', 'losers', 'finals')),
  ADD COLUMN IF NOT EXISTS loser_next_bracket_entry_id UUID
    REFERENCES public.bracket_entries(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS loser_next_slot TEXT CHECK (loser_next_slot IN ('A', 'B')),
  ADD COLUMN IF NOT EXISTS is_bracket_reset BOOLEAN NOT NULL DEFAULT false;

-- 3. Player numeric skill rating (2.00 - 6.00) & DUPR ID
ALTER TABLE public.players
  ADD COLUMN IF NOT EXISTS skill_rating NUMERIC(3,2)
    CHECK (skill_rating IS NULL OR (skill_rating >= 1.00 AND skill_rating <= 7.00)),
  ADD COLUMN IF NOT EXISTS dupr_id TEXT;

-- 4. Session v2 columns: QR join code, fairness caps, timers & fee tracking
ALTER TABLE public.sessions
  ADD COLUMN IF NOT EXISTS join_code TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS max_consecutive_wins INTEGER DEFAULT 2
    CHECK (max_consecutive_wins IS NULL OR max_consecutive_wins > 0),
  ADD COLUMN IF NOT EXISTS target_match_minutes INTEGER NOT NULL DEFAULT 15
    CHECK (target_match_minutes > 0),
  ADD COLUMN IF NOT EXISTS auto_stage BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS allow_self_checkin BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS require_checkin_approval BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS allow_player_scoring BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS fee_mode TEXT NOT NULL DEFAULT 'none'
    CHECK (fee_mode IN ('none', 'fixed', 'split_total', 'court_rent')),
  ADD COLUMN IF NOT EXISTS fee_amount NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS court_rent_rate NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS session_hours NUMERIC(4,2) NOT NULL DEFAULT 2.0,
  ADD COLUMN IF NOT EXISTS extra_fees NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS peak_surcharge_per_hour NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS peak_start_hour INTEGER NOT NULL DEFAULT 18 CHECK (peak_start_hour BETWEEN 0 AND 23),
  ADD COLUMN IF NOT EXISTS peak_hours_override NUMERIC(4,2) CHECK (peak_hours_override IS NULL OR peak_hours_override >= 0),
  ADD COLUMN IF NOT EXISTS currency_symbol TEXT NOT NULL DEFAULT '₱';

ALTER TABLE public.sessions
  DROP CONSTRAINT IF EXISTS sessions_fee_mode_check;

ALTER TABLE public.sessions
  ADD CONSTRAINT sessions_fee_mode_check
  CHECK (fee_mode IN ('none', 'fixed', 'split_total', 'court_rent'));

CREATE INDEX IF NOT EXISTS idx_sessions_join_code
  ON public.sessions (join_code) WHERE status = 'active';

-- 5. Per-court skill tier & rotation mode override
ALTER TABLE public.courts
  ADD COLUMN IF NOT EXISTS tier TEXT NOT NULL DEFAULT 'open'
    CHECK (tier IN ('open', 'beginner', 'intermediate', 'competitive', 'king')),
  ADD COLUMN IF NOT EXISTS mode_override TEXT
    CHECK (mode_override IS NULL OR mode_override IN (
      'random', 'balanced', 'rotating_doubles', 'paddle_stack',
      'winners_stay', 'king_of_court', 'manual'
    ));

-- 6. Session players: late-joiner offset, Duo Locks, payment & guest check-in
ALTER TABLE public.session_players
  ADD COLUMN IF NOT EXISTS games_offset INTEGER NOT NULL DEFAULT 0 CHECK (games_offset >= 0),
  ADD COLUMN IF NOT EXISTS partner_group_id TEXT,
  ADD COLUMN IF NOT EXISTS payment_status TEXT NOT NULL DEFAULT 'unpaid'
    CHECK (payment_status IN ('unpaid', 'paid_cash', 'paid_ewallet', 'waived')),
  ADD COLUMN IF NOT EXISTS amount_paid NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS is_guest BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS pending_approval BOOLEAN NOT NULL DEFAULT false;

-- 7. Code-scoped public RPC for QR Live Board (no broad anon SELECT required)
CREATE OR REPLACE FUNCTION public.get_live_board_by_code(p_join_code TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_session public.sessions%ROWTYPE;
BEGIN
  SELECT * INTO v_session
  FROM public.sessions
  WHERE upper(join_code) = upper(trim(p_join_code))
    AND status = 'active'
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  RETURN jsonb_build_object(
    'session', to_jsonb(v_session),
    'courts', COALESCE((
      SELECT jsonb_agg(to_jsonb(c) ORDER BY c.court_number)
      FROM public.courts c
      WHERE c.session_id = v_session.id
    ), '[]'::jsonb),
    'players', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', sp.id,
          'player_id', sp.player_id,
          'full_name', p.full_name,
          'nickname', p.nickname,
          'gender', p.gender,
          'skill_level', p.initial_skill_level,
          'skill_rating', p.skill_rating,
          'status', sp.status,
          'waiting_since', sp.waiting_since,
          'games_played', sp.games_played,
          'games_offset', sp.games_offset,
          'partner_group_id', sp.partner_group_id
        )
        ORDER BY sp.waiting_since
      )
      FROM public.session_players sp
      JOIN public.players p ON p.id = sp.player_id
      WHERE sp.session_id = v_session.id
        AND sp.pending_approval = false
    ), '[]'::jsonb)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_live_board_by_code(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_live_board_by_code(TEXT) TO anon, authenticated;

-- 8. Helper to convert internal matchmaking rating (default 1200) into 2.0-5.0 half-stars
CREATE OR REPLACE FUNCTION public.stars_from_rating(p_rating INTEGER)
RETURNS NUMERIC(2,1)
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_rating < 1000 THEN 2.0
    WHEN p_rating < 1100 THEN 2.5
    WHEN p_rating < 1250 THEN 3.0
    WHEN p_rating < 1350 THEN 3.5
    WHEN p_rating < 1450 THEN 4.0
    WHEN p_rating < 1600 THEN 4.5
    ELSE 5.0
  END;
$$;

GRANT EXECUTE ON FUNCTION public.stars_from_rating(INTEGER) TO anon, authenticated;

-- 9. Seed initial player_ratings from chosen 2.0-5.0 star skill_rating when present
CREATE OR REPLACE FUNCTION public.handle_new_player_ratings()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_start_rating INTEGER;
BEGIN
  IF NEW.skill_rating IS NOT NULL THEN
    v_start_rating := LEAST(1800, GREATEST(800, 1200 + ROUND((NEW.skill_rating - 3.0) * 200)::INTEGER));
  ELSE
    SELECT starting_rating INTO v_start_rating FROM public.app_settings WHERE id = 1;
    v_start_rating := COALESCE(v_start_rating, 1200);
  END IF;

  INSERT INTO public.player_ratings (player_id, format, rating, highest_rating)
  VALUES
    (NEW.id, 'singles', v_start_rating, v_start_rating),
    (NEW.id, 'doubles', v_start_rating, v_start_rating)
  ON CONFLICT (player_id, format) DO NOTHING;
  RETURN NEW;
END;
$$;
