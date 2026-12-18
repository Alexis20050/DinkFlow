# MFGC Pickleball — Security Checklist

- [x] **No Secrets in Client Code**: `AppConfig` only reads `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` via `--dart-define-from-file`.
- [x] **No Secrets in Git**: `.gitignore` excludes `config.json`, `.env*`, `*.secret*`, `key.properties`, `*.jks`, `*.keystore`.
- [x] **Template Only**: `config.example.json` contains placeholders only.
- [x] **RLS Enabled & Forced**: Every table in `public` has `ENABLE ROW LEVEL SECURITY` and `FORCE ROW LEVEL SECURITY`.
- [x] **Anonymous Access Denied**: `REVOKE ALL ... FROM PUBLIC, anon` on all tables and RPC functions.
- [x] **Organizer Authorization**: `public.is_organizer()` verifies `auth.uid()` against active `organizer_profiles` in both RLS policies and `SECURITY DEFINER` RPCs (`SET search_path = public, pg_temp`).
- [ ] **Supabase Auth Dashboard**: Disable "Enable Sign Ups" and "Anonymous Sign-Ins" in Supabase Authentication settings, and create the organizer user + insert their `user_id` into `public.organizer_profiles`.
