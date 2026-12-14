# Architecture

## Overview

Ludo is a client–server game. The **server owns the truth**: it stores the room
and match state in PostgreSQL, generates every dice roll, validates every move
against the rules engine, and broadcasts the resulting state. The Flutter app
renders that state and, for offline matches only, runs an identical copy of the
rules engine locally.

```
┌────────────────────────────┐        HTTPS / REST        ┌──────────────────────────────┐
│        Flutter app         │  ───────────────────────▶  │      Node.js / Express       │
│  Android / iOS             │                            │  auth · profile · history    │
│                            │        Socket.IO           │  leaderboard · friends       │
│  AppState                  │  ◀───────────────────────▶ │  rooms · admin               │
│   ├─ ApiClient (REST)      │                            │                              │
│   ├─ SocketClient (acks)   │                            │  GameService                 │
│   ├─ LocalGameController   │                            │   ├─ rooms & seats           │
│   └─ OnlineGameController  │                            │   ├─ matchmaking queue       │
│                            │                            │   ├─ AI scheduler            │
│  engine/ (Dart mirror)     │                            │   ├─ reconnect & forfeit     │
│  boards/ (4p + 6p painters)│                            │   └─ stats finalisation      │
└────────────────────────────┘                            │                              │
                                                          │  Engine (pure, no I/O)       │
                                                          │   types · boards · rules · AI│
                                                          └──────────────┬───────────────┘
                                                                         │ SQL
                                                                         ▼
                                                          ┌──────────────────────────────┐
                                                          │ PostgreSQL 14+               │
                                                          │ users, profiles, settings,   │
                                                          │ refresh_tokens, games,       │
                                                          │ game_players, game_results,  │
                                                          │ rooms, room_seats, friends,  │
                                                          │ notifications, reports,      │
                                                          │ app_settings, schema_migrations│
                                                          └──────────────────────────────┘
```

## Backend modules

| Path | Responsibility |
| --- | --- |
| `src/server.ts` | Boot: connect DB, run migrations, seed admin, mount HTTP + Socket.IO, graceful shutdown |
| `src/config/env.ts` | Environment parsing and production guards (JWT length, etc.) |
| `src/engine/types.ts` | Domain types, rule set, events, default rules |
| `src/engine/boards.ts` | Board geometry: 4-player ring and dedicated 6-player hex ring |
| `src/engine/engine.ts` | Pure rules: `createGame`, `getLegalMoves`, `rollDice`, `applyMove` |
| `src/engine/ai.ts` | Rule-based move scoring for easy / medium / hard |
| `src/db/` | Driver-agnostic `Db` interface, PostgreSQL and PGlite implementations, migrations |
| `src/auth/` | bcrypt password hashing, JWT access tokens, hashed rotating refresh tokens, middleware |
| `src/http/app.ts` | Express app: helmet CSP, CORS, rate limits, routes, static admin console, error envelope |
| `src/http/routes/` | `auth`, `me`, `public`, `social`, `rooms`, `admin` |
| `src/realtime/gateway.ts` | Socket.IO auth middleware, ack wrapper, event wiring, per-socket rate limit |
| `src/realtime/game-service.ts` | The authoritative room/match service and all realtime state transitions |
| `src/services/users.ts`, `src/services/seed.ts` | User queries, public projections, admin bootstrap |
| `public/admin/` | Build-free admin SPA (HTML + CSS + JS), served under `/admin/` |

### Why an I/O-free engine

`createGame`, `getLegalMoves`, `rollDice` and `applyMove` take plain objects and
return plain objects. That buys three things:

1. The same code is tested without a database or network (`test/engine.test.ts`).
2. Game state can be serialised to `jsonb` and restored after a restart.
3. The Dart port can be verified line-by-line against the TypeScript source.

`rollDice(state, playerId, rng)` receives the RNG; production passes
`Math.random`, tests pass deterministic functions. The HTTP/Socket layer never
accepts a dice value from a client.

## Realtime flow

```
Client                          Gateway                       GameService                DB
  │  connect (access token)        │                              │                      │
  ├───────────────────────────────▶│ verify token, join user room │                      │
  │◀── connection:ready ───────────┤                              │                      │
  │                                │── resume(user) ─────────────▶│── load active room ──▶│
  │◀── session:resume {room,game} ─┤                              │                      │
  │                                │                              │                      │
  │── room:create (ack) ──────────▶│─────────────────────────────▶│ create + persist ───▶│
  │◀── {ok,data: RoomView} ────────┤                              │                      │
  │◀── room:update ────────────────┤◀── emitRoom ─────────────────┤                      │
  │                                │                              │                      │
  │── game:roll (gameId, ack) ────▶│─────────────────────────────▶│ rollDice(rng)        │
  │◀── {ok,data: GameView} ────────┤                              │ persist state ──────▶│
  │◀── game:state ─────────────────┤◀── broadcast ────────────────┤                      │
  │                                │                              │                      │
  │── game:move (gameId, token) ──▶│─────────────────────────────▶│ applyMove + AI turn  │
  │◀── game:state / game:finished ─┤◀── broadcast ────────────────┤ finalise stats ─────▶│
```

Every client action is an **acknowledged** Socket.IO event. The ack body is
`{ok: true, data}` or `{ok: false, error: {code, message, details}}`. Errors are
also emitted as `game:error` so a client that lost the ack still sees them.
`GameService` broadcasts the full `GameView` after every accepted action, so a
client can recover from a missed packet with `game:resume`.

### Turn loop

```
rollDice
  ├─ six ×3 and threeSixesForfeit → forfeit turn
  ├─ no legal moves             → auto-pass, advance turn
  └─ legal moves                → phase = move
applyMove
  ├─ capture / finish / six     → same player rolls again
  ├─ all four tokens home       → append rank, check game over
  └─ otherwise                  → advance turn
```

AI seats use the same loop: the scheduler calls `rollDice` with the server RNG,
then `chooseAiMove`, then `applyMove`, with a configurable delay
(`AI_TURN_DELAY_MS`). The AI never receives hidden information and never
bypasses legality checks.

## Room and match model

A **room** is a lobby with up to `mode` seats. Each seat is either empty, a
human (`user_id`), or an AI (`is_ai`, `difficulty`). A room moves from
`waiting` → `active` → `finished`. Private rooms are joined by a six-character
code; public rooms appear in `rooms:list`; quick match puts the player in a
per-mode queue and fills empty seats with bots after
`MATCHMAKING_AI_FILL_SECONDS`.

When a match starts, a `games` row and one `game_players` row per seat are
created. The serialised `GameState` is stored on the room so a process restart
can restore live matches (`GameService.restore()` at boot).

### Disconnects, resigning and abandonment

- A human socket disconnect marks the seat `connected = false`. The game waits
  up to `RECONNECT_GRACE_SECONDS` (default 120). Reconnecting emits
  `session:resume` (and answers `game:resume`) with the current state.
- If the grace period expires, the seat is taken over by a medium AI so the
  remaining humans can finish. The original `user_id` is kept so the result
  still counts for their statistics.
- An explicit resign does the same immediately and counts as a loss.
- Idle waiting rooms are cleaned up after `ROOM_IDLE_MINUTES`.

## Data model

- `users` — identity, role (`player` / `admin`), guest flag, ban flag.
- `profiles` — avatar, bio, country, aggregate stats (`games_played`,
  `games_won`, `tokens_captured`, streaks).
- `user_settings` — sound, music, haptics, theme, language, notifications.
- `refresh_tokens` — SHA-256 hashes of refresh tokens, rotation and revocation.
- `games` — mode, status, timestamps, serialised live state.
- `game_players` — seat, result rank, tokens home, captures.
- `game_results` — winner, rankings, finished timestamp.
- `rooms` / `room_seats` — lobby state and live match reference.
- `friends` — pending/accepted/declined requests.
- `notifications` — in-app notifications (game results, friend events).
- `reports` — player reports for moderation.
- `app_settings` — admin-tunable key/value settings.
- `schema_migrations` — applied migration filenames.

Migrations live in `backend/migrations/` and are applied exactly once by
`src/db/migrate-runner.ts`, both at boot and via `npm run migrate`.

## Flutter client

| Layer | Files | Notes |
| --- | --- | --- |
| Bootstrap | `main.dart` | `ChangeNotifierProvider<AppState>`, theme, splash |
| Core | `core/config.dart`, `api_client.dart`, `socket_client.dart`, `storage.dart`, `audio.dart`, `app_state.dart` | Server URL, REST, acks, secure token store, sound, session orchestration |
| Models | `models/user.dart`, `models/room.dart` | Mirrors of public API payloads |
| Offline engine | `engine/types.dart`, `boards.dart`, `game_engine.dart`, `ai.dart` | Dart port of the TypeScript rules for local play |
| Controllers | `game/game_controller.dart`, `local_game_controller.dart`, `online_game_controller.dart`, `room_controller.dart` | Shared UI contract over local and online sources |
| Rendering | `boards/board_geometry.dart`, `boards/ludo_board.dart` | 15×15 grid for 4p; hex geometry for 6p; token animation and tap targets |
| Widgets | `widgets/*` | Buttons, fields, cards, avatars, dice, loading states |
| Screens | `screens/*` | 21 screens, listed in the README/status doc |

`GameController` is the interface the game screen talks to. `LocalGameController`
wraps the Dart engine and persists an in-progress offline game; it also records
the result in local history. `OnlineGameController` sends socket actions and
applies server `GameView`s, ignoring stale sequence numbers. The game screen is
therefore identical for offline and online matches.

The theme (`core/theme.dart`) exposes one light and one dark `ThemeData` built
from the fixed palette. It uses no gradients, shadows, gold or glow, and the
board painters only use flat fills and strokes.

## Security

- Passwords hashed with bcrypt; refresh tokens random 48-byte values stored as
  SHA-256 hashes and rotated on every refresh.
- Access tokens are short-lived JWTs (`ACCESS_TOKEN_TTL`, default 30m).
- Socket connections require a valid access token and reject banned accounts.
- All `/api` routes are rate limited (300/min), auth routes more strictly
  (40/15min); each socket has an 80-actions/10s budget.
- Request bodies are validated with Zod; errors use a single envelope.
- Helmet sets a strict CSP; the admin SPA uses external CSS/JS only, with
  `style-src 'unsafe-inline'` solely for dynamic chart bar heights.
- Game actions are authorised twice: the socket user must own the seat, and the
  engine re-checks turn, phase and move legality.

## Scaling notes

The current deployment is a single Node process with in-memory rooms plus
PostgreSQL persistence. For horizontal scaling, move the room registry,
matchmaking queues and AI timers to a shared store (Redis) and use the
Socket.IO Redis adapter for cross-instance broadcasts. The database schema and
engine already support this because they hold no process-local state.
