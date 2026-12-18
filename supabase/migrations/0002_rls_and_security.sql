-- ============================================================================
-- MFGC Pickleball - 0002 Row Level Security & Privilege Hardening
-- ============================================================================

-- Helper function to verify the authenticated user is an active organizer.
CREATE OR REPLACE FUNCTION public.is_organizer()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.organizer_profiles op
    WHERE op.user_id = auth.uid()
      AND op.is_active = true
  );
$$;

REVOKE ALL ON FUNCTION public.is_organizer() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_organizer() TO authenticated;

-- Enable RLS on all tables and create strict organizer-only policies
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizer_profiles',
    'app_settings',
    'rank_tiers',
    'matchmaking_settings',
    'players',
    'player_ratings',
    'sessions',
    'session_players',
    'courts',
    'tournaments',
    'teams',
    'team_members',
    'matches',
    'match_participants',
    'match_games',
    'tournament_entries',
    'bracket_entries',
    'rating_history',
    'audit_logs'
  ]
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', t);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY;', t);
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon;', t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.%I TO authenticated;', t);

    EXECUTE format('DROP POLICY IF EXISTS organizer_all_%I ON public.%I;', t, t);
    EXECUTE format(
      'CREATE POLICY organizer_all_%I ON public.%I FOR ALL TO authenticated USING (public.is_organizer()) WITH CHECK (public.is_organizer());',
      t, t
    );
  END LOOP;
END;
$$;

-- Prevent non-organizer or direct deletes on players who have match history
CREATE OR REPLACE FUNCTION public.prevent_player_delete_with_history()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.match_participants WHERE player_id = OLD.id) THEN
    RAISE EXCEPTION 'Cannot permanently delete player % with historical match records. Archive the player instead.', OLD.id;
  END IF;
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_player_delete ON public.players;
CREATE TRIGGER trg_prevent_player_delete
  BEFORE DELETE ON public.players
  FOR EACH ROW EXECUTE FUNCTION public.prevent_player_delete_with_history();
