# Testing

## Automated backend tests

From `backend/`:

```bash
npm run typecheck     # tsc --noEmit
npx vitest run        # all suites
npx vitest run test/engine.test.ts
npx vitest            # watch mode
```

The suites use an **embedded PostgreSQL** (PGlite) and an in-memory realtime
transport, so they need no database server, no ports and no network. Dice are
driven by deterministic RNGs in engine tests.

Current result on the authoring machine:

```
Test Files  3 passed (3)
Tests       52 passed (52)
```

### `test/engine.test.ts` — 29 tests

| Group | Covers |
| --- | --- |
| Board geometry | Independent 4p/6p specs; relative→global mapping; safe cells differ per seat |
| Game creation | 4p/6p creation; duplicate id rejection; serialised state validation |
| Rolling | Turn ownership; no double roll; six required to release; four release moves; auto-pass; triple-six forfeit; extra turn on six |
| Movement | Legal move application; wrong token/no dice rejection; capture on open squares; never capture on safe; exact finish; no overshoot; ranking only when all four tokens are home; game finish + last-place ranking; full 6p game |
| Six-player engine | Start offsets and no cross-arm capture; multi-token capture; AI-only 6p game to a ranked finish |
| AI | Prefers capture over release; prefers finishing; never returns an illegal move at any difficulty; completes a 4p AI game |

### `test/integration.test.ts` — 18 tests

Boots the real Express app against PGlite.

- Health, register/login/profile, duplicate account and bad password rejection.
- Refresh-token rotation and old-token invalidation, guest accounts, settings.
- Admin endpoints refuse normal players.
- Room creation with AI seats, unauthorised roll rejection, live-state privacy,
  server-side roll persistence, legal move + turn recording, public room
  listing, one-active-game rule.
- Game finalisation writes results, stats and notifications; leaderboards.
- Friend request send/accept; report creation/resolution; ban and unban.

### `test/realtime.test.ts` — 5 tests

Boots a real HTTP server + Socket.IO client against PGlite.

- Sockets without a valid token are rejected; authenticated sockets receive
  `connection:ready`.
- Private room create → join by code → ready → start, with ack validation.
- Reconnect emits `session:resume` with the active game.
- Quick match matches two players and fills remaining seats with bots.

### Adding tests

- Engine tests: import from `src/engine/`, pass a fixed RNG such as
  `() => 0.99` (rolls 6) or a sequence queue, assert on returned state/events.
- HTTP tests: use the helpers in `test/integration.test.ts` (`register`,
  `request`) and `inMemoryDb()`.
- Realtime tests: follow the `connect(token)` / `emitAck` helpers in
  `test/realtime.test.ts`.

## Real PostgreSQL verification

The suites intentionally do not require a server, so they use PGlite. Before a
production launch, verify against the real database:

1. Start PostgreSQL (`docker compose up postgres`).
2. Set `DATABASE_URL` in `backend/.env`.
3. Run `npm run migrate`, then exercise the API with `curl` or the admin
   console: register, create a room, play a full match, check
   `game_results`, `profiles` and `notifications`.
4. Check `npm run build` produces `dist/` and `node dist/server.js` boots.

If you want the integration suite itself to point at PostgreSQL, change the
test harness to use `getDb()` instead of `inMemoryDb()` in a throwaway branch;
do not point tests at a production database.

## Flutter checks (after platform bootstrap)

```bash
cd app
flutter create . --platforms=android,ios --org com.ludogame
flutter pub get
flutter analyze
```

`flutter analyze` is the meaningful static gate. `app/test/engine_test.dart`
contains engine parity tests mirroring the backend suite (board geometry,
rolling, captures, safe squares, exact finish, rankings, 6-player games, AI
legality, a full AI game). Run them with:

```bash
flutter test
```

They were written here but could not be executed without the Flutter SDK; the
first CI run (see `.github/workflows/flutter.yml`) or local `flutter test` will
confirm them. Recommended next additions:

- a widget test that pumps `GameScreen` with a fixed `LocalGameState` and taps
  the dice and a token;
- golden tests for the 4-player and 6-player boards in light and dark themes.

## Manual QA checklist

### Accounts and shell

- [ ] Splash → Welcome render in light and dark themes.
- [ ] Sign up with a new email/username; duplicate email/username shows a
      clear error.
- [ ] Log in with email and with username; wrong password shows an error.
- [ ] Guest login works and is labelled as a guest.
- [ ] Dashboard loads stats, recent history and leaderboard preview.
- [ ] Profile edit (name, bio, avatar, country) persists after restart.
- [ ] Settings toggle sound/music/haptics/theme/notifications and persist.
- [ ] Sound settings sliders change volume and preview sounds.
- [ ] Log out returns to Welcome; protected screens are unreachable.
- [ ] Kill and relaunch the app; the session refreshes without re-login.

### Offline play

- [ ] Play with AI: pick 4p and 6p, each difficulty, start a match.
- [ ] Dice tap rolls once; token taps offer only legal moves.
- [ ] Six releases a token and grants another roll.
- [ ] Capture sends the opponent token back; extra turn is applied.
- [ ] Safe square prevents capture.
- [ ] Exact roll required to finish; overshoot is not offered.
- [ ] Four tokens home → results screen with correct ranking.
- [ ] Leaving mid-game and returning restores the saved board.
- [ ] Offline result appears in History → Offline.
- [ ] 6p board is hexagonal with six arms, not a stretched 4p board.

### Online play

- [ ] Create a private 4p room; code is six characters and copyable.
- [ ] Second account joins by code; both see seat updates.
- [ ] Host adds bots, removes a bot, starts when all humans are ready.
- [ ] Non-host cannot start; unready players block start.
- [ ] Turn indicator, dice and legal moves match the server.
- [ ] Two devices see the same board after every action.
- [ ] Kill the app mid-match and relaunch within the grace period; state
      resumes and play continues.
- [ ] Wait past `RECONNECT_GRACE_SECONDS`; a bot takes over and the match
      continues.
- [ ] Resign shows a confirmation; the seat becomes a bot; result counts.
- [ ] Finished online match appears in History with rank and winner.
- [ ] 6p quick match fills empty seats with bots after the configured wait.

### Social and admin

- [ ] Add a friend by username; accept from the other account.
- [ ] Report a player; duplicate report is rejected.
- [ ] Leaderboard all-time and weekly show sane ranks.
- [ ] Admin console logs in only with the admin account.
- [ ] Admin overview totals/series render; chart bars have heights.
- [ ] Ban a user; their session is revoked and login is refused with a reason.
- [ ] Unban restores access.
- [ ] Report status can be moved to reviewing/resolved/dismissed.
- [ ] Admin settings can create/update a key.

### Visual policy

- [ ] No gradients, gold accents, glow, or heavy shadows anywhere.
- [ ] Palette matches: navy `#14243A`, charcoal `#20252B`, off-white
      `#F5F6F8`, surface `#FFFFFF`, text `#17212F`, slate `#737D89`, accent
      `#356AC3`, borders `#E1E5EA`; dark bg `#15191F`, dark surface `#20262E`,
      white text, secondary `#AAB2BD`, accent `#5B8FE8`.
- [ ] Text and controls remain legible at large font sizes and on small phones.
- [ ] Tokens are tappable on both boards; stacks are distinguishable.
