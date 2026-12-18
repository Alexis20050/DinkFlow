# MFGC Pickleball — System Architecture

## 1. Overview
MFGC Pickleball is a single-organizer mobile application built with Flutter and backed by Supabase (PostgreSQL + Auth + RPC). There is no intermediate custom backend server; business-critical mutations (match completion, Elo recalculation, bracket advancement, court locking) execute atomically inside PostgreSQL RPC functions protected by Row Level Security (RLS) and explicit organizer authorization checks.

## 2. Layering & Directory Structure
Feature-first clean architecture with pragmatic separation:

- **`lib/app/`**: Application-wide routing (`GoRouter` with 5-tab `StatefulShellRoute`) and Material 3 light/dark themes.
- **`lib/core/`**:
  - `config/`: `--dart-define-from-file` environment configuration (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`). Never holds secret keys.
  - `constants/`: App-wide constants, rank tier defaults, timezone helpers (`Asia/Manila`).
  - `errors/`: Typed `AppException` hierarchy and user-friendly error mapping (network, auth, validation, conflict).
  - `services/`: Supabase client wrapper, local draft persistence, CSV/JSON export service.
  - `algorithms/`: Pure Dart deterministic algorithms (Matchmaking Engine, Elo Calculator, Bracket Generator) — 100% unit-testable without network.
  - `widgets/`: Reusable UI components (MFGC brand header, status badges, loading/empty/error states, confirmation sheets).
- **`lib/features/`**: Each feature (`auth`, `dashboard`, `players`, `sessions`, `courts`, `matchmaking`, `matches`, `tournaments`, `rankings`, `history`, `settings`) contains:
  - `domain/`: Immutable typed models (`fromJson`/`toJson`, `copyWith`) and enums.
  - `data/`: Repositories communicating with Supabase tables and RPCs.
  - `presentation/`: Riverpod `AsyncNotifier` / `Notifier` controllers, screens, and bottom sheets.

## 3. State Management
- **Riverpod (`flutter_riverpod`)**: Reactive state for auth session, active playing session, court cards, waiting queue, player directory, and leaderboards.
- Unsaved score drafts are persisted locally via `SharedPreferences` keyed by `match_id` so network interruptions or accidental closures never lose in-progress score entry.
- Match submissions use a client-generated `idempotency_key` (UUID v4) stored on the `matches` / `audit_logs` table so retries are safe and never double-apply wins, losses, or Elo changes.

## 4. Security Architecture
- **Publishable Key Only**: The mobile app initializes Supabase with `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` via `--dart-define-from-file=config.json`.
- **No Public Signup**: Sign-up is disabled in Supabase Auth; only the authorized organizer account (registered in `organizer_profiles`) can authenticate.
- **RLS Everywhere**: Every table has `ALTER TABLE ... ENABLE ROW LEVEL SECURITY`. Anonymous (`anon`) role has zero table access. Authenticated users must pass `public.is_organizer()` (`EXISTS (SELECT 1 FROM public.organizer_profiles WHERE user_id = auth.uid() AND is_active = true)`).
- **Atomic RPCs**: `SECURITY DEFINER` functions set `SET search_path = public, pg_temp`, verify `public.is_organizer()` at entry, and lock rows (`SELECT ... FOR UPDATE`) to prevent race conditions.
