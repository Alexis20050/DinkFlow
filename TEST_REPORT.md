# MFGC Pickleball — Test Report

## Automated Test Results
- **Test Runner:** `flutter test`
- **Status:** 25/25 tests passed (0 failed, 0 skipped)

### Covered Suites
1. **`test/matchmaking_engine_test.dart`** (13 tests):
   - 4 players / 1 doubles court, 8 players / 2 courts, 10 players / 2 courts, 24 players / 4 courts
   - More courts than eligible players, insufficient players, odd player counts (7 players / 2 courts)
   - All players resting, exclusion of resting/left players & unavailable courts
   - Fair waiting queue prioritization (fewer games played first)
   - Balanced matchmaking (minimizing team rating difference)
   - Rotating doubles (minimizing repeated partners)
   - Manual matchmaking validation (rejects duplicate players & active players)
2. **`test/score_and_elo_test.dart`** (7 tests):
   - Win-by-2 validation, score cap override, tie & below-target rejection, Best-of-3 validation
   - Rank tier mapping (Unranked placement < 5 matches, Bronze through Grandmaster)
3. **`test/tournament_generator_test.dart`** (4 tests):
   - Single Elimination with non-power-of-two competitors (5 teams, 3 Round 1 byes)
   - Round Robin without duplicate pairings (5 teams -> 10 unique pairings)
   - Round Robin tie-breaker ordering (wins -> head-to-head -> point diff -> points for)
   - CSV export escaping & secret-free output verification
4. **`test/widget_test.dart`** (1 test):
   - Safe handling of missing `--dart-define-from-file` configuration

## Database & Security Verification
- `supabase/tests/rls_verification.sql` provided to verify `FORCE ROW LEVEL SECURITY` and `anon` role denial on a local/disposable PostgreSQL instance.
- No fake players or test matches were inserted into the production Supabase database.
