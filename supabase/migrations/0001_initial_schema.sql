-- ============================================================================
-- MFGC Pickleball - 0001 Initial Schema
-- Normalized PostgreSQL schema with UUID PKs, UTC timestamps, and strict constraints.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. Organizer Profiles & Configuration
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.organizer_profiles (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL DEFAULT 'MFGC Organizer',
  email TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.app_settings (
  id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  starting_rating INTEGER NOT NULL DEFAULT 1200 CHECK (starting_rating BETWEEN 400 AND 3000),
  placement_matches INTEGER NOT NULL DEFAULT 5 CHECK (placement_matches BETWEEN 0 AND 30),
  provisional_k_factor INTEGER NOT NULL DEFAULT 64 CHECK (provisional_k_factor BETWEEN 8 AND 128),
  standard_k_factor INTEGER NOT NULL DEFAULT 32 CHECK (standard_k_factor BETWEEN 8 AND 128),
  elo_algorithm_version TEXT NOT NULL DEFAULT 'elo_v1',
  default_target_score INTEGER NOT NULL DEFAULT 11 CHECK (default_target_score > 0),
  default_win_by_two BOOLEAN NOT NULL DEFAULT true,
  timezone TEXT NOT NULL DEFAULT 'Asia/Manila',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.app_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.rank_tiers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  min_rating INTEGER,
  max_rating INTEGER,
  sort_order INTEGER NOT NULL UNIQUE,
  color_hex TEXT NOT NULL,
  is_placement BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.rank_tiers (name, min_rating, max_rating, sort_order, color_hex, is_placement) VALUES
  ('Unranked',    NULL, NULL, 0, '#6B7280', true),
  ('Bronze',      0,    1099, 1, '#B45309', false),
  ('Silver',      1100, 1299, 2, '#64748B', false),
  ('Gold',        1300, 1499, 3, '#D97706', false),
  ('Platinum',    1500, 1699, 4, '#0284C7', false),
  ('Diamond',     1700, 1899, 5, '#4F46E5', false),
  ('Master',      1900, 2099, 6, '#9333EA', false),
  ('Grandmaster', 2100, NULL, 7, '#DC2626', false)
ON CONFLICT (name) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.matchmaking_settings (
  id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  games_played_weight NUMERIC(6,2) NOT NULL DEFAULT 100.0,
  wait_time_weight NUMERIC(6,2) NOT NULL DEFAULT 25.0,
  consecutive_penalty NUMERIC(6,2) NOT NULL DEFAULT 80.0,
  repeat_partner_penalty NUMERIC(6,2) NOT NULL DEFAULT 50.0,
  repeat_opponent_penalty NUMERIC(6,2) NOT NULL DEFAULT 20.0,
  rating_diff_weight NUMERIC(6,2) NOT NULL DEFAULT 0.5,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.matchmaking_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 2. Players & Ratings
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.players (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  full_name TEXT NOT NULL CHECK (length(trim(full_name)) > 0),
  nickname TEXT,
  avatar_url TEXT,
  initial_skill_level TEXT NOT NULL DEFAULT 'Intermediate'
    CHECK (initial_skill_level IN ('Beginner', 'Intermediate', 'Advanced', 'Open')),
  is_archived BOOLEAN NOT NULL DEFAULT false,
  archived_at TIMESTAMPTZ,
  registered_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_players_active_name ON public.players (is_archived, lower(full_name));

CREATE TABLE IF NOT EXISTS public.player_ratings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  player_id UUID NOT NULL REFERENCES public.players(id) ON DELETE CASCADE,
  format TEXT NOT NULL CHECK (format IN ('singles', 'doubles')),
  rating INTEGER NOT NULL DEFAULT 1200 CHECK (rating >= 100),
  highest_rating INTEGER NOT NULL DEFAULT 1200 CHECK (highest_rating >= 100),
  ranked_matches_played INTEGER NOT NULL DEFAULT 0 CHECK (ranked_matches_played >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (player_id, format)
);

CREATE INDEX IF NOT EXISTS idx_player_ratings_format_rating ON public.player_ratings (format, rating DESC);

-- Automatically provision singles & doubles rating rows when a player is created
CREATE OR REPLACE FUNCTION public.handle_new_player_ratings()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_start_rating INTEGER;
BEGIN
  SELECT starting_rating INTO v_start_rating FROM public.app_settings WHERE id = 1;
  v_start_rating := COALESCE(v_start_rating, 1200);

  INSERT INTO public.player_ratings (player_id, format, rating, highest_rating)
  VALUES
    (NEW.id, 'singles', v_start_rating, v_start_rating),
    (NEW.id, 'doubles', v_start_rating, v_start_rating)
  ON CONFLICT (player_id, format) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_player_provision_ratings ON public.players;
CREATE TRIGGER trg_player_provision_ratings
  AFTER INSERT ON public.players
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_player_ratings();

-- ----------------------------------------------------------------------------
-- 3. Playing Sessions, Attendance & Courts
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'completed', 'cancelled')),
  format TEXT NOT NULL DEFAULT 'doubles'
    CHECK (format IN ('singles', 'doubles')),
  is_ranked BOOLEAN NOT NULL DEFAULT true,
  matchmaking_mode TEXT NOT NULL DEFAULT 'rotating_doubles'
    CHECK (matchmaking_mode IN ('random', 'balanced', 'rotating_doubles', 'manual')),
  partner_mode TEXT NOT NULL DEFAULT 'rotating'
    CHECK (partner_mode IN ('fixed', 'rotating')),
  target_score INTEGER NOT NULL DEFAULT 11 CHECK (target_score > 0),
  win_by_two BOOLEAN NOT NULL DEFAULT true,
  score_cap INTEGER CHECK (score_cap IS NULL OR score_cap >= target_score),
  best_of INTEGER NOT NULL DEFAULT 1 CHECK (best_of IN (1, 3)),
  rest_period_minutes INTEGER NOT NULL DEFAULT 0 CHECK (rest_period_minutes >= 0),
  started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_sessions_status ON public.sessions (status, started_at DESC);

CREATE TABLE IF NOT EXISTS public.session_players (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL REFERENCES public.sessions(id) ON DELETE CASCADE,
  player_id UUID NOT NULL REFERENCES public.players(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'available'
    CHECK (status IN ('available', 'waiting', 'playing', 'resting', 'left_session')),
  joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  left_at TIMESTAMPTZ,
  waiting_since TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_played_at TIMESTAMPTZ,
  games_played INTEGER NOT NULL DEFAULT 0 CHECK (games_played >= 0),
  consecutive_games INTEGER NOT NULL DEFAULT 0 CHECK (consecutive_games >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (session_id, player_id)
);

CREATE INDEX IF NOT EXISTS idx_session_players_lookup ON public.session_players (session_id, status);

CREATE TABLE IF NOT EXISTS public.courts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL REFERENCES public.sessions(id) ON DELETE CASCADE,
  court_number INTEGER NOT NULL CHECK (court_number > 0),
  name TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'available'
    CHECK (status IN ('available', 'reserved', 'in_progress', 'unavailable')),
  current_match_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (session_id, court_number)
);

CREATE INDEX IF NOT EXISTS idx_courts_session_status ON public.courts (session_id, status);

-- ----------------------------------------------------------------------------
-- 4. Teams & Tournaments
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.tournaments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID REFERENCES public.sessions(id) ON DELETE SET NULL,
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  format TEXT NOT NULL
    CHECK (format IN ('single_elimination', 'round_robin', 'king_of_court')),
  match_format TEXT NOT NULL DEFAULT 'doubles'
    CHECK (match_format IN ('singles', 'doubles')),
  seeding_mode TEXT NOT NULL DEFAULT 'rating'
    CHECK (seeding_mode IN ('rating', 'random', 'manual')),
  status TEXT NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'in_progress', 'completed', 'cancelled')),
  has_third_place BOOLEAN NOT NULL DEFAULT false,
  is_ranked BOOLEAN NOT NULL DEFAULT false,
  target_score INTEGER NOT NULL DEFAULT 11 CHECK (target_score > 0),
  win_by_two BOOLEAN NOT NULL DEFAULT true,
  score_cap INTEGER CHECK (score_cap IS NULL OR score_cap >= target_score),
  best_of INTEGER NOT NULL DEFAULT 1 CHECK (best_of IN (1, 3)),
  tiebreak_rules JSONB NOT NULL DEFAULT '["wins","head_to_head","point_diff","points_for","manual"]'::jsonb,
  champion_team_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.teams (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID REFERENCES public.sessions(id) ON DELETE SET NULL,
  tournament_id UUID REFERENCES public.tournaments(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.team_members (
  team_id UUID NOT NULL REFERENCES public.teams(id) ON DELETE CASCADE,
  player_id UUID NOT NULL REFERENCES public.players(id) ON DELETE RESTRICT,
  PRIMARY KEY (team_id, player_id)
);

-- ----------------------------------------------------------------------------
-- 5. Matches, Participants & Games (Authoritative Match Results)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID REFERENCES public.sessions(id) ON DELETE SET NULL,
  tournament_id UUID REFERENCES public.tournaments(id) ON DELETE SET NULL,
  court_id UUID REFERENCES public.courts(id) ON DELETE SET NULL,
  format TEXT NOT NULL CHECK (format IN ('singles', 'doubles')),
  is_ranked BOOLEAN NOT NULL DEFAULT true,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'reserved', 'in_progress', 'completed', 'cancelled', 'walkover', 'forfeit')),
  winner_side TEXT CHECK (winner_side IN ('A', 'B')),
  target_score INTEGER NOT NULL DEFAULT 11 CHECK (target_score > 0),
  win_by_two BOOLEAN NOT NULL DEFAULT true,
  score_cap INTEGER CHECK (score_cap IS NULL OR score_cap >= target_score),
  best_of INTEGER NOT NULL DEFAULT 1 CHECK (best_of IN (1, 3)),
  team_a_score INTEGER NOT NULL DEFAULT 0 CHECK (team_a_score >= 0),
  team_b_score INTEGER NOT NULL DEFAULT 0 CHECK (team_b_score >= 0),
  walkover_counts_for_stats BOOLEAN NOT NULL DEFAULT false,
  idempotency_key UUID UNIQUE,
  scheduled_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  started_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  cancelled_at TIMESTAMPTZ,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.courts
  ADD CONSTRAINT fk_courts_current_match
  FOREIGN KEY (current_match_id) REFERENCES public.matches(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_matches_session_status ON public.matches (session_id, status);
CREATE INDEX IF NOT EXISTS idx_matches_completed_at ON public.matches (completed_at DESC) WHERE status IN ('completed', 'walkover', 'forfeit');

CREATE TABLE IF NOT EXISTS public.match_participants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id UUID NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  player_id UUID NOT NULL REFERENCES public.players(id) ON DELETE RESTRICT,
  side TEXT NOT NULL CHECK (side IN ('A', 'B')),
  slot INTEGER NOT NULL CHECK (slot IN (1, 2)),
  rating_before INTEGER,
  UNIQUE (match_id, player_id),
  UNIQUE (match_id, side, slot)
);

CREATE INDEX IF NOT EXISTS idx_match_participants_player ON public.match_participants (player_id, match_id);

CREATE TABLE IF NOT EXISTS public.match_games (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id UUID NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  game_number INTEGER NOT NULL CHECK (game_number BETWEEN 1 AND 3),
  team_a_score INTEGER NOT NULL CHECK (team_a_score >= 0),
  team_b_score INTEGER NOT NULL CHECK (team_b_score >= 0),
  winner_side TEXT NOT NULL CHECK (winner_side IN ('A', 'B')),
  UNIQUE (match_id, game_number)
);

-- ----------------------------------------------------------------------------
-- 6. Tournament Entries & Brackets
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.tournament_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id UUID NOT NULL REFERENCES public.tournaments(id) ON DELETE CASCADE,
  team_id UUID NOT NULL REFERENCES public.teams(id) ON DELETE CASCADE,
  seed INTEGER,
  wins INTEGER NOT NULL DEFAULT 0,
  losses INTEGER NOT NULL DEFAULT 0,
  points_for INTEGER NOT NULL DEFAULT 0,
  points_against INTEGER NOT NULL DEFAULT 0,
  manual_tiebreak_order INTEGER,
  UNIQUE (tournament_id, team_id)
);

CREATE TABLE IF NOT EXISTS public.bracket_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id UUID NOT NULL REFERENCES public.tournaments(id) ON DELETE CASCADE,
  round_number INTEGER NOT NULL CHECK (round_number > 0),
  match_index INTEGER NOT NULL CHECK (match_index >= 0),
  is_third_place BOOLEAN NOT NULL DEFAULT false,
  match_id UUID REFERENCES public.matches(id) ON DELETE SET NULL,
  team_a_id UUID REFERENCES public.teams(id) ON DELETE SET NULL,
  team_b_id UUID REFERENCES public.teams(id) ON DELETE SET NULL,
  winner_team_id UUID REFERENCES public.teams(id) ON DELETE SET NULL,
  is_bye BOOLEAN NOT NULL DEFAULT false,
  next_bracket_entry_id UUID REFERENCES public.bracket_entries(id) ON DELETE SET NULL,
  next_slot TEXT CHECK (next_slot IN ('A', 'B')),
  UNIQUE (tournament_id, round_number, match_index, is_third_place)
);

-- ----------------------------------------------------------------------------
-- 7. Rating History & Audit Logs
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.rating_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id UUID NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  player_id UUID NOT NULL REFERENCES public.players(id) ON DELETE RESTRICT,
  format TEXT NOT NULL CHECK (format IN ('singles', 'doubles')),
  previous_rating INTEGER NOT NULL,
  rating_change INTEGER NOT NULL,
  new_rating INTEGER NOT NULL,
  k_factor INTEGER NOT NULL,
  algorithm_version TEXT NOT NULL DEFAULT 'elo_v1',
  calculated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (match_id, player_id)
);

CREATE INDEX IF NOT EXISTS idx_rating_history_player ON public.rating_history (player_id, format, calculated_at DESC);

CREATE TABLE IF NOT EXISTS public.audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_user_id UUID,
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id UUID,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_audit_logs_created ON public.audit_logs (created_at DESC);

-- ----------------------------------------------------------------------------
-- 8. Generic updated_at Trigger
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizer_profiles', 'app_settings', 'matchmaking_settings',
    'players', 'player_ratings', 'sessions', 'session_players',
    'courts', 'tournaments', 'matches'
  ]
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_updated_at_%I ON public.%I;', t, t);
    EXECUTE format(
      'CREATE TRIGGER trg_updated_at_%I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();',
      t, t
    );
  END LOOP;
END;
$$;
