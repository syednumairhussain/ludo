# Project Status and Limitations

This document is the honest ledger of what has been built, what has been
verified, and what has not.

Last updated: 2026-12-14.

## Verified in this environment

| Item | Evidence |
| --- | --- |
| TypeScript compiles cleanly | `npm run typecheck` passes |
| Backend test suite | `npx vitest run` → **52/52 passing** (3 files) |
| Rules engine correctness | 29 tests: geometry, rolling, movement, capture, safe cells, exact finish, rankings, 6p games, AI legality |
| HTTP API | 18 integration tests on the real Express app with PGlite |
| Realtime | 5 tests: socket auth, room lifecycle, reconnect/resume, matchmaking + bot fill |
| Admin console | Implemented and wired to the admin API; CSP-safe static assets |
| Migrations | Applied at boot and by `npm run migrate`; exercised by every integration test |
| Sound assets | Generated WAV files present under `app/assets/sounds/` |
| Design policy | Static scan found no gradients, gold, glow or box shadows in the Flutter source |
| CI workflows | `.github/workflows/backend.yml` (typecheck + tests) and `.github/workflows/flutter.yml` (Android release APK artifact) |

## Written but not compiled in this environment

The Flutter app (`app/`) is complete at the source level:

- 20 screens: Splash, Welcome, Login, Signup, Guest, Dashboard, Mode Select,
  4P/6P Game, Play with AI, Online, Create Room, Join Room, Room Lobby,
  Profile, Leaderboard, History, Settings, Sound Settings, How to Play, About,
  Results.
- Offline gameplay with the Dart rules engine and easy/medium/hard AI.
- Online gameplay over Socket.IO with reconnect, resign-to-bot, room codes,
  matchmaking and mixed human/AI seats.
- 4-player grid board and a **dedicated** hexagonal 6-player board with their
  own geometry, safe cells and token maths.
- Light/dark themes using the fixed corporate palette.
- Profile/history/leaderboard/settings/report-player integration with the API.

**But the Flutter SDK, Dart SDK, Android SDK and Xcode were not available here.**
The app has not been compiled, run on an emulator/device, analyzed by
`flutter analyze`, or packaged. Do not treat the mobile build as done until you
run the steps in [deployment.md](deployment.md#7-mobile-app-build).

Expected first-run work after `flutter create .`:

- resolve any analyzer findings from the generated platform setup;
- confirm plugin versions resolve for your Flutter channel;
- fix platform-specific issues (cleartext HTTP on Android, ATS on iOS);
- run the manual QA checklist in [testing.md](testing.md).

## Not built

| Item | Reason / next step |
| --- | --- |
| APK / AAB / IPA | No Flutter/Android/Xcode toolchain here. `.github/workflows/flutter.yml` builds a release APK on GitHub Actions (artifact `ludo-apk`) once the repo is pushed; locally use `flutter build apk/appbundle/ipa`. |
| App icons and splash images | Platform folders do not exist yet; add them after `flutter create .`. |
| Store listing assets/screenshots | Requires a running build. |
| Push notifications (FCM) | `FCM_*` env vars are reserved; no delivery code is wired. In-app notification records are created on game results and friend events, and the API exposes them, but there is no device push or notification inbox UI. |
| In-app friends screen | Friends REST API is complete and tested; the mobile UI does not expose a friends list/requests screen yet. |
| Real PostgreSQL run | Tests use PGlite. Run the API against PostgreSQL before launch. |
| Horizontal scaling | Single-process room registry/AI timers; use Redis + Socket.IO adapter to scale out. |
| Localisation | UI strings are English only; the `language` setting is stored but not used to translate. |
| Rule-variant UI | The engine accepts a partial `RuleSet`, but rooms expose no rule toggles; every shipped match uses the documented defaults. |
| Licences | No `LICENSE` file; add one if publishing. |

## Intentional design decisions

- **Server authority.** Online clients never send dice values and never decide
  legality. `game:roll` and `game:move` carry only a game id and token index.
- **AI fairness.** The AI calls `getLegalMoves` and scores those moves; it does
  not read the RNG or future rolls.
- **No wagering.** There is no currency, purchase, loot box or real-money prize
  anywhere in the schema, API or UI.
- **Solid palette only.** Navy/charcoal/off-white/slate/accent with the fixed
  hex values from the brief; no gold, gradients, glow or heavy shadows.
- **Guest access.** Guests can play and keep local progress but cannot receive
  friend requests and are hidden from public profiles.
- **Resign semantics.** Resigning hands the seat to a medium bot so the other
  humans finish; the result still counts for the resigning account.

## Repository map

```
ludo/
├─ app/                     Flutter client (see app/README.md equivalent below)
│  ├─ lib/core/             config, API, socket, storage, audio, app state
│  ├─ lib/engine/           Dart rules engine and AI
│  ├─ lib/game/             local/online controllers, room controller
│  ├─ lib/boards/           geometry + painters for 4p and 6p
│  ├─ lib/models/           user and room models
│  ├─ lib/screens/          20 screens
│  ├─ lib/widgets/          shared UI
│  ├─ assets/sounds/        generated WAV effects
│  └─ pubspec.yaml
├─ backend/
│  ├─ src/engine/           pure rules + AI
│  ├─ src/http/             Express app and routes
│  ├─ src/realtime/         Socket.IO gateway + authoritative game service
│  ├─ src/auth/             passwords, JWT, refresh tokens, middleware
│  ├─ src/db/               driver abstraction, migrations, seed
│  ├─ src/services/         user queries, admin bootstrap
│  ├─ migrations/           001_init.sql
│  ├─ public/admin/         admin SPA
│  ├─ scripts/              sound generator
│  ├─ test/                 engine, integration, realtime suites
│  ├─ .env.example
│  └─ Dockerfile
├─ docs/                    this documentation set
├─ docker-compose.yml
└─ README.md
```

## Suggested next milestones

1. `flutter create .`, `flutter pub get`, `flutter analyze`, fix findings.
2. Run a full offline 4p/6p match on an emulator; verify board painting and tap
   targets on small screens.
3. Deploy the backend with PostgreSQL and HTTPS; run two-device online QA.
4. Add Flutter engine parity tests and a widget smoke test.
5. Add the friends/notifications UI and, if needed, real FCM delivery.
6. Generate signed release artefacts and store listing assets.
