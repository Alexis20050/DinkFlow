# MFGC Pickleball — Business Rules

1. **Single Organizer Control**: Only the authenticated organizer in `organizer_profiles` can read or write data. Public signup and anonymous access are disabled.
2. **Non-Destructive Player History**: Players with any `match_participants` record cannot be permanently deleted; they are archived (`is_archived = true`) and can be restored anytime.
3. **Authoritative Statistics**: Win/loss counts, win percentages, and streaks are computed from completed `matches` + `match_participants`, never manually edited.
4. **Attendance Isolation**: Changing a player's status (`available`, `waiting`, `resting`, `left_session`) only affects future match assignments; in-progress matches are untouched.
5. **Court Safety**: Occupied courts (`reserved` or `in_progress`) cannot be removed until the match is completed, cancelled, or reassigned.
6. **Matchmaking Fairness**:
   - No player in two simultaneous active matches.
   - Eligible players only (`available`/`waiting`).
   - Priority order: fewest games played -> longest wait time -> avoid consecutive matches -> minimize repeat partners -> minimize repeat opponents -> balance team ratings.
7. **Elo Ranking**:
   - Separate `singles` and `doubles` ratings starting at 1,200 MMR.
   - Placement period: 5 completed ranked matches per format (`K = 64` provisional, `K = 32` standard).
   - Casual matches and byes do not affect Elo or ranked match counts.
   - Doubles uses team average rating for expected score, applying each player's individual K-factor.
   - Historical score corrections recalculate all subsequent ranked matches of that format in chronological order.
8. **Idempotency & Bracket Integrity**:
   - Match completion accepts a client-generated `idempotency_key` UUID to prevent duplicate submissions.
   - Correcting a tournament match whose downstream match has already started/completed is blocked unless explicitly forced by the organizer.
