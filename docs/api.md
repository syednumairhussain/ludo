# REST API Reference

Base URL: `http://<host>:4000`

All JSON. Authenticated endpoints expect:

```
Authorization: Bearer <accessToken>
```

A machine-readable description is in [openapi.yaml](openapi.yaml).

## Conventions

- Success responses return the resource directly (for example `{ "user": … }`).
- Errors use one envelope:

  ```json
  { "error": { "code": "VALIDATION_ERROR", "message": "Invalid request",
               "details": [{ "path": "email", "message": "Invalid email" }] } }
  ```

- Validation failures are `400`/`422`, missing auth `401`, banned accounts
  `403`, missing resources `404`, conflicts `409`, rate limits `429`.
- Access tokens are JWTs valid for `ACCESS_TOKEN_TTL` (default 30 minutes).
  Refresh tokens are opaque, single-use and rotated on every refresh.
- Rate limits: `/api/*` 300 requests/minute per IP; `/api/auth/*`
  40 requests/15 minutes per IP.

## Health

### `GET /health`

No auth. Returns server liveness.

```json
{ "status": "ok", "uptime": 42, "time": "2026-01-01T12:00:00.000Z" }
```

## Authentication

### `POST /api/auth/register`

```json
{
  "email": "player@example.com",
  "password": "at-least-8-characters",
  "username": "player_one",
  "displayName": "Player One"
}
```

`username` is 3–20 letters, numbers or underscores. `displayName` is 2–30
characters. Returns `201`:

```json
{
  "user": { "id": "usr_…", "username": "player_one", "displayName": "Player One",
            "avatar": "avatar_1", "stats": { "gamesPlayed": 0, "…": "…" }, "…": "…" },
  "tokens": {
    "accessToken": "eyJ…",
    "refreshToken": "opaque-random-value",
    "accessExpiresIn": "30m",
    "refreshExpiresAt": "2026-02-01T12:00:00.000Z"
  }
}
```

See [Public user object](#public-user-object).

### `POST /api/auth/login`

```json
{ "identifier": "player@example.com or player_one", "password": "…" }
```

Returns the same session body as register. `401 INVALID_CREDENTIALS` on bad
credentials, `403 ACCOUNT_BANNED` with the ban reason.

### `POST /api/auth/guest`

```json
{ "displayName": "Guest" }
```

`displayName` is optional (defaults to `Guest ####`). Returns `201` with a
session. Guests cannot receive friend requests and their profile is hidden from
public lookups.

### `POST /api/auth/refresh`

```json
{ "refreshToken": "opaque-random-value" }
```

Returns a new access token **and a new refresh token**. The presented refresh
token is revoked. `401 INVALID_REFRESH` when expired, revoked or unknown.

### `POST /api/auth/logout`

```json
{ "refreshToken": "opaque-random-value" }
```

Revokes the refresh token and returns `204`. Missing or malformed body is still
`204` (idempotent).

### `GET /api/auth/username-available?username=player_one`

```json
{ "available": true }
```

### `GET /api/auth/email-available?email=player@example.com`

```json
{ "available": false }
```

## Current user

All routes require auth.

### `GET /api/me`

```json
{
  "user": { "id": "usr_…", "…": "…" },
  "settings": {
    "soundEnabled": true,
    "musicEnabled": false,
    "hapticsEnabled": true,
    "theme": "system",
    "language": "en",
    "notificationsEnabled": true
  }
}
```

### `PATCH /api/me`

Any subset of:

```json
{ "displayName": "New Name", "bio": "Short bio", "avatar": "avatar_3", "country": "PK" }
```

`avatar` must be one of `avatar_1 … avatar_8`. Returns `{ "user": … }`.

### `GET /api/me/settings`

```json
{ "settings": { "soundEnabled": true, "…": "…" } }
```

### `PUT /api/me/settings`

Any subset of `soundEnabled`, `musicEnabled`, `hapticsEnabled`,
`theme` (`light|dark|system`), `language`, `notificationsEnabled`. Returns the
updated settings.

### `GET /api/me/history?page=1&limit=20`

`limit` is 1–50. Returns the current user's matches, newest first:

```json
{
  "page": 1, "limit": 20, "total": 42,
  "games": [
    {
      "id": "game_…", "mode": 4, "status": "finished",
      "createdAt": "2026-01-01T12:00:00.000Z",
      "finishedAt": "2026-01-01T12:14:00.000Z",
      "rank": 1, "tokensHome": 4, "playerCount": 4,
      "winnerId": "usr_…", "winnerName": "Player One",
      "rankings": ["usr_…", "usr_…", "usr_…", "usr_…"]
    }
  ]
}
```

## Public data

### `GET /api/leaderboard?period=all|weekly&limit=50&page=1`

`limit` 1–100. Entries are public users plus a `rank`:

```json
{
  "period": "all",
  "entries": [
    { "id": "usr_…", "username": "player_one", "displayName": "Player One",
      "avatar": "avatar_1", "stats": { "gamesPlayed": 10, "gamesWon": 6,
      "tokensCaptured": 24, "currentStreak": 2, "bestStreak": 4, "winRate": 60 },
      "rank": 1 }
  ]
}
```

`weekly` ranks by wins in the last 7 days and returns the lighter shape
`{ id, username, displayName, avatar, stats: { gamesPlayed, gamesWon, winRate } }`.

### `GET /api/users/:id`

Public profile (guests excluded). Includes `friendCount`.

### `GET /api/games/:id`

Works with or without auth. Returns the summary, players and (for participants
or finished games) the serialised game state.

```json
{
  "id": "game_…", "mode": 4, "status": "finished",
  "createdAt": "…", "finishedAt": "…",
  "winnerId": "usr_…", "rankings": ["usr_…", "…"],
  "players": [
    { "seat": 0, "userId": "usr_…", "name": "Player One", "isAI": false,
      "difficulty": null, "color": "#356AC3", "rank": 1, "tokensHome": 4,
      "captures": 3, "avatar": "avatar_1" }
  ],
  "state": { "…": "full GameState, participants/finished only" }
}
```

### `POST /api/reports`

Auth required.

```json
{ "reportedUserId": "usr_…", "reason": "abuse", "details": "optional, max 500" }
```

`reason` is one of `abuse`, `cheating`, `inappropriate_name`, `harassment`,
`other`. Returns `201 { "id": "…", "status": "open" }`. Duplicate open reports
against the same player return `409`.

## Friends

All routes require auth.

### `GET /api/friends`

```json
{
  "friends":  [ { "requestId": "…", "direction": "friend", "status": "accepted",
                  "since": "…", "user": { "id": "usr_…", "username": "…",
                  "displayName": "…", "avatar": "avatar_1", "gamesWon": 3 } } ],
  "incoming": [ { "requestId": "…", "direction": "incoming", "…": "…" } ],
  "outgoing": [ { "requestId": "…", "direction": "outgoing", "…": "…" } ]
}
```

### `POST /api/friends/requests`

```json
{ "username": "player_two" }
```

Creates a pending request (`201 { "id": "…", "status": "pending" }`). If the
target already sent you a pending request, it is accepted immediately and the
response is `200 { "status": "accepted" }`. Self-add, banned users and guests
are rejected.

### `POST /api/friends/requests/:id/accept`

`200 { "status": "accepted" }`.

### `POST /api/friends/requests/:id/decline`

`204`.

### `DELETE /api/friends/:id`

Removes a friend or a request. `204`.

## Notifications

All routes require auth.

### `GET /api/me/notifications`

Latest 50:

```json
{ "notifications": [ { "id": "…", "title": "Victory!",
                       "body": "You won the 4-player match",
                       "data": { "type": "game_result", "gameId": "…", "rank": 1, "won": true },
                       "read": false, "createdAt": "…" } ] }
```

### `POST /api/me/notifications/:id/read`

`204`.

### `POST /api/me/notifications/read-all`

`204`.

## Rooms (REST helpers)

All routes require auth. Lobby actions are normally sent over Socket.IO; these
REST helpers exist for clients that create or join a room before opening the
socket.

### `POST /api/rooms`

```json
{ "mode": 4, "visibility": "private", "fillWithBots": false, "aiDifficulty": "medium" }
```

`mode` is `4` or `6`; `visibility` is `private` or `public`; `aiDifficulty` is
`easy|medium|hard`. `fillWithBots` fills every empty seat with bots. Returns
`201 { "room": RoomView }`.

### `POST /api/rooms/join`

```json
{ "code": "ABC123" }
```

Returns `{ "room": RoomView }`. Codes are six characters.

### `GET /api/rooms?mode=4`

Lists public waiting rooms: `{ "rooms": [RoomView…] }`.

### `GET /api/rooms/:code`

Public lobby snapshot by code: `{ "room": RoomView }`, or `404`.

### `POST /api/rooms/:code/invite`

```json
{ "username": "player_two" }
```

Notifies a friend about the room. `202 { "invited": true }`.

### `RoomView`

```json
{
  "id": "room_…", "code": "ABC123", "mode": 4, "visibility": "public",
  "status": "waiting", "hostId": "usr_…", "gameId": null,
  "createdAt": "…",
  "seats": [
    { "seat": 0, "userId": "usr_…", "name": "Player One", "isAI": false,
      "difficulty": "medium", "ready": true, "connected": true, "color": "#356AC3" }
  ],
  "canStart": true
}
```

## Admin

All routes require auth **and** the `admin` role. The console is at `/admin/`.

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/admin/overview` | Totals, 7-day signups/games, daily series, recent games, top players |
| `GET` | `/api/admin/users?search=&page=1&limit=25` | Paginated user list |
| `PATCH` | `/api/admin/users/:id` | `{ isBanned?, banReason?, role? }`; banning revokes sessions |
| `GET` | `/api/admin/games?status=&mode=&page=1&limit=25` | Paginated game list |
| `GET` | `/api/admin/games/:id` | Game detail, players and up to 500 moves |
| `GET` | `/api/admin/reports?status=open` | Reports with reporter/reported summaries |
| `PATCH` | `/api/admin/reports/:id` | `{ status: open\|reviewing\|resolved\|dismissed }` |
| `GET` | `/api/admin/settings` | All `app_settings` keys |
| `PUT` | `/api/admin/settings/:key` | `{ value: <any JSON> }` |

Admins cannot ban or demote their own account.

## Public user object

Used by `/api/me`, leaderboard and profile endpoints:

```json
{
  "id": "usr_…",
  "email": "player@example.com",
  "username": "player_one",
  "displayName": "Player One",
  "role": "player",
  "isGuest": false,
  "isBanned": false,
  "createdAt": "2026-01-01T12:00:00.000Z",
  "avatar": "avatar_1",
  "bio": "",
  "country": null,
  "stats": {
    "gamesPlayed": 10,
    "gamesWon": 6,
    "tokensCaptured": 24,
    "currentStreak": 2,
    "bestStreak": 4,
    "winRate": 60
  }
}
```

## Error codes

| Code | Typical status | Meaning |
| --- | --- | --- |
| `VALIDATION_ERROR` | 422 | Zod validation failed; `details` lists paths |
| `BAD_REQUEST` | 400 | Semantically invalid request |
| `BAD_JSON` | 400 | Malformed JSON body |
| `UNAUTHORIZED` | 401 | Missing access token |
| `TOKEN_EXPIRED` | 401 | Access token invalid or expired |
| `INVALID_CREDENTIALS` | 401 | Wrong identifier or password |
| `INVALID_REFRESH` | 401 | Refresh token expired/revoked |
| `ACCOUNT_BANNED` | 403 | Banned account tried to sign in |
| `FORBIDDEN` | 403 | Not allowed (for example non-admin) |
| `NOT_FOUND` | 404 | Resource does not exist |
| `CONFLICT` | 409 | Duplicate account/friend/report |
| `RATE_LIMITED` | 429 | Too many requests |
| `INTERNAL` | 500 | Unexpected server error |
