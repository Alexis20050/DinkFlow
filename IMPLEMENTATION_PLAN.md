# MFGC Pickleball — Implementation Plan

## Project Identity
- **Application Name:** MFGC Pickleball
- **Organization:** Maa Foursquare Gospel Church
- **Flutter Project:** `mfgc_pickleball`
- **Android Package:** `com.mfgc.pickleball`
- **Supabase Project:** `mfgc-pickleball`
- **Timezone:** `Asia/Manila` (stored as UTC in PostgreSQL, displayed in Asia/Manila)

## Phased Rollout

### Phase 1 — Foundation (In Progress)
- [x] Initialize Flutter project (`com.mfgc.pickleball`) and Git repository
- [x] Configure `.gitignore` and `config.example.json` (no secrets in repo)
- [ ] Add core packages (`supabase_flutter`, `flutter_riverpod`, `go_router`, `fl_chart`, `intl`, `uuid`, `shared_preferences`, `path_provider`, `share_plus`, `collection`, `image_picker`, `mocktail`)
- [ ] Design & author normalized PostgreSQL schema (`supabase/migrations/`) with UUID PKs, strict constraints, RLS policies, and `SECURITY DEFINER` RPC functions
- [ ] Implement `AppConfig` (`--dart-define-from-file`), `SupabaseService`, error handling, and organizer-only authentication (`AuthRepository`, `LoginScreen`, session recovery)
- [ ] Implement Material 3 Light/Dark theme with MFGC Navy (`#102A43`) & Accent Gold (`#E5BE50`) and 5-tab `GoRouter` shell (Home, Players, Play, Rankings, History)

### Phase 2 — Player Management
- [ ] `Player` & `PlayerRating` models and `PlayersRepository`
- [ ] Permanent player directory with search, filter (active/archived, skill tier), and duplicate-name detection warning
- [ ] Add individual player, quick-add multiple players, edit player, archive/restore (never hard-delete players with match history)
- [ ] Player profile screen with computed win/loss stats, recent matches, and rating progression chart

### Phase 3 — Session & Court Management
- [ ] `Session`, `SessionPlayer`, `Court` models and `SessionsRepository`
- [ ] Create/resume/end playing session (singles/doubles, ranked/casual, matchmaking mode, target score 11/15/21/custom, win-by-2, score cap, best-of-1/3, optional rest period)
- [ ] Dynamic court management (arbitrary court count, add/remove safely, states: available, reserved, in_progress, unavailable)
- [ ] Live attendance management (available, waiting, playing, resting, left_session) affecting future assignments only

### Phase 4 — Smart Matchmaking Engine
- [ ] Pure Dart deterministic matchmaking engine (`lib/core/algorithms/matchmaking_engine.dart`) with configurable random seed
- [ ] Modes: Random, Balanced (rating-based), Rotating Doubles (minimize repeat partners/opponents), and Manual assignment with rule validation
- [ ] Fair waiting queue prioritization (games played, wait time, consecutive-match avoidance)
- [ ] Preview, regenerate unstarted matchups, swap players, and assign to available courts

### Phase 5 — Score Entry, Elo Rankings & Analytics
- [ ] One-handed mobile score-entry bottom sheet (large +/- buttons, numeric input, win-by-2 & cap validation, best-of-1/3, walkover/forfeit/cancel, draft preservation, idempotency key)
- [ ] Atomic PostgreSQL `complete_match` RPC (records games, updates match status, releases court, computes Elo ratings with provisional K=64 / standard K=32, writes `rating_history`)
- [ ] Historical `correct_match_result` + chronological `recalculate_ratings` RPC
- [ ] Leaderboards (Singles, Doubles, Session, All-time, Monthly) & `fl_chart` analytics (rating progression, partner synergy, head-to-head, point differential)

### Phase 6 — Tournament Bracketing System
- [ ] Single Elimination (arbitrary competitor count, automatic byes, seeding: rating/random/manual, optional 3rd-place match, automatic advancement, downstream correction guard)
- [ ] Round Robin (all matchups without duplicates, odd competitor handling, dynamic court assignment, configurable tie-breakers)
- [ ] King of the Court (multi-court winner/loser rotation, fair queue)
- [ ] Interactive `CustomPainter` / scrollable & zoomable bracket visualization

### Phase 7 — Final Optimization, Export & Release
- [ ] CSV & JSON export (players, rankings, match history, session results, tournament standings) without secrets
- [ ] Comprehensive unit, widget, and database integration tests covering all 28+ mandatory scenarios
- [ ] Security audit, `flutter analyze`, and Android release APK build verification
