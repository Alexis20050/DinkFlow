# MFGC Pickleball — Database Schema

All timestamps are stored in UTC (`TIMESTAMPTZ`) and converted to `Asia/Manila` (UTC+8) in the client UI and monthly leaderboard rollups. All primary keys are `UUID`.

## Core Tables

| Table | Purpose | Key Constraints |
|---|---|---|
| `organizer_profiles` | Maps authorized `auth.users` ID to the organizer | `user_id` PK -> `auth.users(id)` |
| `app_settings` | Global Elo & scoring configuration (singleton `id = 1`) | `starting_rating` 400..3000, `placement_matches` 0..30 |
| `rank_tiers` | Configurable rank tier thresholds (Unranked..Grandmaster) | `name` UNIQUE, `sort_order` UNIQUE |
| `matchmaking_settings` | Configurable weights for fair matchmaking (singleton `id = 1`) | Positive numeric weights |
| `players` | Permanent player directory (archived, never deleted if history exists) | `full_name` non-empty, `initial_skill_level` check |
| `player_ratings` | Separate `singles` & `doubles` ratings per player | UNIQUE `(player_id, format)` |
| `sessions` | Playing sessions with format, scoring, and matchmaking rules | `format`, `status`, `best_of` IN (1, 3) |
| `session_players` | Player attendance & fair-queue counters per session | UNIQUE `(session_id, player_id)` |
| `courts` | Dynamic court configuration per session | UNIQUE `(session_id, court_number)` |
| `tournaments` | Single Elimination, Round Robin, King of the Court events | `format` check |
| `teams` / `team_members` | Fixed doubles pairs or singles competitors | PK `(team_id, player_id)` |
| `matches` | Authoritative match records & lifecycle | `idempotency_key` UNIQUE |
| `match_participants` | Historical player participation & `rating_before` | UNIQUE `(match_id, player_id)` & `(match_id, side, slot)` |
| `match_games` | Per-game scores (Best-of-1 or Best-of-3) | UNIQUE `(match_id, game_number)` |
| `tournament_entries` | Tournament seeds & Round Robin standings | UNIQUE `(tournament_id, team_id)` |
| `bracket_entries` | Single-elimination bracket nodes & advancement links | UNIQUE `(tournament_id, round_number, match_index, is_third_place)` |
| `rating_history` | Immutable Elo audit trail per ranked match & player | UNIQUE `(match_id, player_id)` |
| `audit_logs` | Organizer action audit trail | Indexed by `created_at DESC` |

## Migrations
1. `supabase/migrations/0001_initial_schema.sql` — Tables, indexes, triggers, and default settings/tiers.
2. `supabase/migrations/0002_rls_and_security.sql` — `is_organizer()`, `FORCE ROW LEVEL SECURITY`, `anon` revocation, non-destructive player delete guard.
3. `supabase/migrations/0003_rpc_functions.sql` — Atomic `SECURITY DEFINER` RPCs for sessions, courts, matches, Elo, brackets, and leaderboards.
