# Sheeshaball

A local-first mobile application for **any pickleball club, open-play group, or tournament director** to manage playing sessions, dynamic courts, matchmaking queues, Elo rankings, player analytics, and tournament brackets.

## Features
- **Local-First & Zero-Setup**: Start managing queues and brackets on-device immediately (`sheeshaball_local_db.json`), with optional Supabase cloud sync.
- **Matchmaking Queue Modes**: Rotating Doubles, Paddle Stack (FIFO), Winners Stay & Split, King of the Court, Skill Balanced, and Random—plus an On Deck preview and tap-to-swap manual overrides.
- **Tournament Bracketing**: Single Elimination, Double Elimination, Round Robin, Rotating-Partner Doubles, and King of the Court with interactive pan/zoom bracket views.

## Setup

1. **Supabase Schema Deployment**
   - Open the Supabase SQL Editor for project `mfgc-pickleball`.
   - Run the migrations in order:
     1. `supabase/migrations/0001_initial_schema.sql`
     2. `supabase/migrations/0002_rls_and_security.sql`
     3. `supabase/migrations/0003_rpc_functions.sql`
   - In **Authentication → Providers → Email**, disable **Enable Sign Ups** and **Anonymous Sign-Ins**.
   - Create your single organizer user in **Authentication → Users**, then insert their UUID into `public.organizer_profiles`:
     ```sql
     INSERT INTO public.organizer_profiles (user_id, display_name, email)
     VALUES ('<YOUR_AUTH_USER_UUID>', 'MFGC Organizer', '<YOUR_EMAIL>');
     ```

2. **Local App Configuration**
   - Copy `config.example.json` to `config.json` (gitignored).
   - Fill in `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. Never place any secret key in `config.json` or Flutter code.

3. **Run & Build**
   ```bash
   flutter run --dart-define-from-file=config.json
   flutter build apk --release --split-per-abi --dart-define-from-file=config.json
   ```

## Documentation
- [ARCHITECTURE.md](ARCHITECTURE.md)
- [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md)
- [BUSINESS_RULES.md](BUSINESS_RULES.md)
- [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md)
- [SECURITY_CHECKLIST.md](SECURITY_CHECKLIST.md)
- [TEST_REPORT.md](TEST_REPORT.md)
