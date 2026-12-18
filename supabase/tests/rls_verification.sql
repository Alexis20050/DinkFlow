-- ============================================================================
-- MFGC Pickleball - RLS & Security Verification Script (Local/Disposable DB)
-- Run in a local or disposable database to verify anonymous & unauthorized denial.
-- ============================================================================

BEGIN;

-- 1. Verify RLS is enabled on every public table
DO $$
DECLARE
  v_unprotected INTEGER;
BEGIN
  SELECT count(*) INTO v_unprotected
  FROM pg_tables
  WHERE schemaname = 'public'
    AND rowsecurity = false;

  IF v_unprotected > 0 THEN
    RAISE EXCEPTION 'SECURITY FAILURE: % public tables do not have RLS enabled!', v_unprotected;
  END IF;
END;
$$;

-- 2. Simulate anonymous role and verify SELECT fails or returns 0 rows / permission denied
SET LOCAL ROLE anon;
DO $$
BEGIN
  BEGIN
    PERFORM * FROM public.players LIMIT 1;
    RAISE EXCEPTION 'SECURITY FAILURE: anon role was able to query public.players!';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: anon role denied access to public.players';
  END;
END;
$$;

RESET ROLE;
ROLLBACK;
