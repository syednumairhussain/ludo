# Ludo

**Play Smart. Play Together.**

A complete multiplayer Ludo game: a Flutter mobile app backed by a
server-authoritative Node.js/TypeScript API, PostgreSQL, Socket.IO realtime
play, a rule-based AI, and a browser admin console.

The repository is a monorepo:

```
ludo/
├─ app/                    Flutter mobile client (Android and iOS)
├─ backend/                TypeScript API, realtime gateway, engine, admin console
├─ docs/                   Architecture, rules, API, protocol, deployment, testing
├─ docker-compose.yml      PostgreSQL + backend for local end-to-end runs
└─ README.md
```

## What is implemented

| Area | Status |
| --- | --- |
| Rules engine (4-player and dedicated 6-player hex board) | Implemented, 29 automated tests |
| Server-authoritative play (dice generated on the server) | Implemented |
| Rule-based AI (easy / medium / hard, no cheating) | Implemented |
| Auth (email/password, guests, JWT access + rotating refresh tokens) | Implemented |
| REST API (profile, settings, history, leaderboard, friends, reports) | Implemented, 18 integration tests |
| Realtime rooms, private codes, matchmaking, bots, reconnect, resign | Implemented, 5 realtime tests |
| Admin console (stats, users, bans, games, reports, settings) | Implemented |
| PostgreSQL migrations and admin/seed scripts | Implemented |
| Flutter app source: 21 screens, 4p/6p boards, offline + online play | Compiled and tested in CI |
| Android release APK | **Built by GitHub Actions** (debug-signed, `ludo-apk` artifact) |
| AAB / iOS IPA | **Not built** — needs a Play signing key / macOS + Xcode |

**52 backend tests pass** (`npx vitest run`) and TypeScript typechecks cleanly.

### Important limitation

The Flutter/Dart SDK, Android SDK and Xcode are **not installed in the
environment where this repository was authored**. The Android release APK is
therefore built on GitHub Actions (`.github/workflows/flutter.yml`), which also
runs `flutter analyze` and the 28 Dart engine tests. The APK has not been run on
a physical device from here, and AAB/IPA builds still need your signing setup.
The exact bootstrap steps are in
[docs/deployment.md](docs/deployment.md#mobile-app-build).

The backend tests run against an embedded PostgreSQL-compatible database
(PGlite), not a hosted PostgreSQL server. The same migrations and queries are
used in production; run the integration suite against a real server before a
production launch if your hosting provider has different SQL behaviour.

## Requirements

- Node.js 20+
- npm 10+
- Flutter 3.22+ with Dart 3.4+ (only needed for the mobile app)
- PostgreSQL 14+ for production (or Docker)

## Install the Android app

Release builds are published on the GitHub releases page:

<https://github.com/syednumairhussain/ludo/releases>

1. On your phone, open the latest release and download `Ludo-1.0.0-release.apk`.
2. Open the downloaded file.
3. Allow "Install unknown apps" for your browser or file manager when Android asks.

Or scan the install QR code: `dist/install-qr.png` (open `dist/install.html`
to see it). The QR points at the latest APK asset, so it always installs the
newest release. The APK is debug-signed for sideloading; a Play Store upload
needs your own signing key.

"Play now" works without any server: it starts a device-local session for
offline AI matches. Sign in only for online rooms, matchmaking, leaderboards
and friends, which need a running backend.

## Quick start: backend

```bash
cd backend
cp .env.example .env          # Windows: copy .env.example .env
# edit .env: DATABASE_URL, JWT_SECRET, ADMIN_EMAIL, ADMIN_PASSWORD
npm install
npm run migrate               # creates the schema
npm run dev                   # API on http://localhost:4000
```

With Docker (starts PostgreSQL and the backend together):

```bash
# from the repository root
set JWT_SECRET=some-long-random-secret-at-least-32-characters   # PowerShell: $env:JWT_SECRET="..."
docker compose up --build
```

Check it is alive:

```bash
curl http://localhost:4000/health
# {"status":"ok","uptime":1,"time":"..."}
```

The admin console is served at <http://localhost:4000/admin/> and logs in with
the `ADMIN_EMAIL` / `ADMIN_PASSWORD` account created on first start.

## Quick start: mobile app

```bash
cd app
flutter create . --platforms=android,ios --org com.ludogame
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:4000
```

`flutter create .` only adds the platform folders (`android/`, `ios/`); it does
not overwrite the Dart sources in `lib/`. Use `10.0.2.2` on the Android
emulator and your machine's LAN IP on a physical device. Full details,
including signing and the application id `com.ludogame.app`, are in
[docs/deployment.md](docs/deployment.md#mobile-app-build).

## Tests

```bash
cd backend
npm run typecheck
npx vitest run
```

Expected: `Test Files 3 passed`, `Tests 52 passed`.
See [docs/testing.md](docs/testing.md) for what each suite covers and how to
run the realtime tests against a real server.

## Documentation

- [docs/architecture.md](docs/architecture.md) — system design, data flow, modules
- [docs/rules.md](docs/rules.md) — boards, movement maths, rule set, AI behaviour
- [docs/api.md](docs/api.md) — REST API reference
- [docs/openapi.yaml](docs/openapi.yaml) — machine-readable OpenAPI 3.1 description
- [docs/socket-protocol.md](docs/socket-protocol.md) — Socket.IO events and payloads
- [docs/deployment.md](docs/deployment.md) — server, database, Docker, mobile builds
- [docs/testing.md](docs/testing.md) — test suites and manual QA checklist
- [docs/status.md](docs/status.md) — exactly what is done, simulated, or unverified
- [docs/flutter-bootstrap.md](docs/flutter-bootstrap.md) — platform folder setup and config

## Repository conventions

- The rules engine is pure and serialisable, with no I/O. The server imports it
  directly; the Flutter client mirrors the same maths in Dart for offline games.
- The client never decides dice values and never sends a dice number. It sends
  `game:roll` or `game:move`, and the server validates against the room state.
- All currency-like or cosmetic rewards are intentionally absent: this is a
  skill game with no wagering.
- Design uses solid colours only — no gradients, gold, glow or heavy shadows.

## Licence

No licence file is included. Add one before publishing if you intend the
project to be open source.
