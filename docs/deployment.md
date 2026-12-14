# Deployment Guide

## 1. Server prerequisites

- Node.js 20+ and npm 10+
- PostgreSQL 14+ (16 recommended)
- A reverse proxy with TLS in production (nginx, Caddy, or a platform load
  balancer)
- Optional: Docker 24+ and Docker Compose v2

## 2. Configuration

Copy `backend/.env.example` to `backend/.env` and set every value. The backend
validates the important ones at boot.

| Variable | Default | Purpose |
| --- | --- | --- |
| `NODE_ENV` | `development` | `production` enables strict JWT checks |
| `PORT` | `4000` | HTTP/Socket.IO port |
| `DATABASE_URL` | — | **Required.** PostgreSQL connection string |
| `JWT_SECRET` | dev fallback | **Required in production**, ≥ 32 chars |
| `ACCESS_TOKEN_TTL` | `30m` | Access token lifetime |
| `REFRESH_TOKEN_DAYS` | `30` | Refresh token lifetime |
| `CORS_ORIGIN` | `*` | Comma-separated allowed origins |
| `ADMIN_EMAIL` | — | Admin account created/promoted on boot |
| `ADMIN_PASSWORD` | — | Admin password for first creation only |
| `AI_TURN_DELAY_MS` | `900` | Delay before an AI seat acts |
| `MATCHMAKING_AI_FILL_SECONDS` | `10` | Wait before filling a quick match with bots |
| `MAX_ROOMS_PER_USER` | `3` | Concurrent waiting rooms per user |
| `ROOM_IDLE_MINUTES` | `45` | Idle waiting-room cleanup |
| `RECONNECT_GRACE_SECONDS` | `120` | Disconnect grace before a bot takes over |
| `TRUST_PROXY` | `false` | Enable behind a trusted reverse proxy |
| `FCM_*` | — | Reserved for push notifications; not wired in this release |

Generate a secret:

```bash
node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"
```

> `ADMIN_PASSWORD` is only used when the admin account does not exist yet. To
> rotate it, sign in and use the normal auth flow or update the password hash
> with a one-off script. There is no shipped default password.

## 3. Database

Create a database and role:

```sql
create role ludo login password 'strong-password';
create database ludo owner ludo;
```

Migrations run automatically at boot and can also be run explicitly:

```bash
cd backend
npm run migrate
npm run seed       # optional: ensure the admin account exists
```

Migrations live in `backend/migrations/`. The runner records applied filenames
in `schema_migrations`, applies each file once inside a transaction, and is
safe to run repeatedly.

### Backups

Use `pg_dump` on a schedule and store the dump off-host:

```bash
pg_dump "$DATABASE_URL" --format=custom --file="ludo-$(date +%F).dump"
```

Test restores periodically. The database is the only stateful component.

## 4. Docker Compose (local or single host)

The repository root contains `docker-compose.yml` with PostgreSQL and the
backend.

```bash
# PowerShell
$env:JWT_SECRET="a-long-random-secret-at-least-32-characters"
$env:ADMIN_EMAIL="admin@example.com"
$env:ADMIN_PASSWORD="a-strong-unique-password"
docker compose up --build
```

Services:

- `postgres` — PostgreSQL 16, data in the `ludo-postgres-data` volume,
  healthchecked.
- `backend` — built from `backend/Dockerfile`, waits for PostgreSQL, exposes
  port 4000.

For production, put TLS in front and never publish the database port.

## 5. Manual (non-Docker) deployment

```bash
cd backend
npm ci
npm run build            # TypeScript -> dist/
NODE_ENV=production node dist/server.js
```

Keep the process alive with systemd, PM2 or your platform's process manager.
Example systemd unit:

```ini
[Unit]
Description=Ludo API
After=network.target postgresql.service

[Service]
Type=simple
User=ludo
WorkingDirectory=/opt/ludo/backend
EnvironmentFile=/opt/ludo/backend/.env
ExecStart=/usr/bin/node dist/server.js
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

The working directory must contain `migrations/` and `public/` alongside
`dist/`, because the runner and admin console read them at runtime. The Docker
image copies both.

## 6. Reverse proxy and TLS

Socket.IO needs HTTP upgrade headers. Minimal nginx server block:

```nginx
server {
  listen 443 ssl http2;
  server_name ludo.example.com;

  ssl_certificate     /etc/letsencrypt/live/ludo.example.com/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/ludo.example.com/privkey.pem;

  location / {
    proxy_pass http://127.0.0.1:4000;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_read_timeout 120s;
  }
}

server {
  listen 80;
  server_name ludo.example.com;
  return 301 https://$host$request_uri;
}
```

Set `TRUST_PROXY=true` and `CORS_ORIGIN=https://ludo.example.com` (plus the
admin console origin if different). The mobile app is not subject to CORS but
the browser admin console is.

Health check: `GET /health`. The admin console is `/admin/`.

## 7. Mobile app build

The Flutter platform folders are **not committed** in this repository: the
authoring environment had no Flutter/Android SDK. Generate them first.

### 7.1 Bootstrap the platform folders

```bash
cd app
flutter create . --platforms=android,ios --org com.ludogame
flutter pub get
```

`flutter create .` adds `android/` and `ios/` and leaves the existing `lib/`
and `pubspec.yaml` intact. It sets the Android application id to
`com.ludogame.ludo`; change it to `com.ludogame.app` with the edits below.

### 7.2 Android identity and permissions

In `android/app/build.gradle.kts` (or `build.gradle` on older templates):

```kotlin
android {
    namespace = "com.ludogame.app"
    defaultConfig {
        applicationId = "com.ludogame.app"
        minSdk = 23
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
}
```

Rename/move `android/app/src/main/kotlin/com/ludogame/ludo/MainActivity.kt` so
its package declaration and folder are `com.ludogame.app`:

```kotlin
package com.ludogame.app

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity()
```

Add to `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

Set the label to **Ludo**:

```xml
<application
    android:label="Ludo"
    android:icon="@mipmap/ic_launcher"
    ...>
```

For local HTTP development only, allow cleartext traffic:

```xml
<application android:usesCleartextTraffic="true" ...>
```

Remove that flag for release and use HTTPS. If you need a per-host exception
instead, use `android:networkSecurityConfig` with a debug-only resource.

### 7.3 iOS identity

In Xcode (or by editing the generated project):

- Display name: **Ludo**
- Bundle identifier: `com.ludogame.app`
- Minimum iOS version: 13.0+
- Signing team: your Apple team

Local HTTP development requires an App Transport Security exception; do not
ship it. In `ios/Runner/Info.plist`, for debug only:

```xml
<key>NSAppTransportSecurity</key>
<dict>
  <key>NSAllowsLocalNetworking</key>
  <true/>
</dict>
```

Release builds should use an HTTPS API URL.

### 7.4 Point the app at the API

The default is `http://localhost:4000`, or `http://10.0.2.2:4000` on the
Android emulator. Override at build time:

```bash
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:4000
flutter build apk --release --dart-define=API_BASE_URL=https://ludo.example.com
```

Users can also change the server URL in Settings; it is stored locally.

### 7.5 Signing

Create an upload keystore:

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA \
  -keysize 2048 -validity 10000 -alias upload
```

Create `android/key.properties` (never commit it):

```properties
storePassword=…
keyPassword=…
keyAlias=upload
storeFile=../upload-keystore.jks
```

Wire the signing config in `android/app/build.gradle.kts` and keep the keystore
outside version control (`*.jks` is already in `.gitignore`).

### 7.6 Build artefacts

```bash
flutter build apk --release        # app-release.apk (sideload / direct distribution)
flutter build appbundle --release  # app-release.aab (Google Play)
```

On macOS with Xcode:

```bash
flutter build ipa --release
```

Every `--release` build needs a working backend URL and the platform signing
setup above. The resulting artefacts are not produced in this repository.

### 7.7 CI build

`.github/workflows/flutter.yml` builds the release APK on GitHub Actions
without any local SDK: it generates the Android shell in a scratch project,
applies the `com.ludogame.app` identity and the `INTERNET` permission, runs
`flutter analyze` and `flutter test` (non-blocking), builds the APK and uploads
it as the `ludo-apk` artifact. `.github/workflows/backend.yml` runs the backend
typecheck and test suite. Push the repository to GitHub to enable both, or run
the same commands locally once the SDK is installed.

Note: the CI APK is signed with the template's debug key, which is fine for
sideloading and testing. Configure the upload keystore above before publishing
to Play.

## 8. Release checklist

- [ ] `JWT_SECRET` is long, random and not the development fallback.
- [ ] `DATABASE_URL` uses TLS (`sslmode=require`) if the database is remote.
- [ ] `CORS_ORIGIN` lists the real admin/website origins, not `*`.
- [ ] `ADMIN_PASSWORD` was changed after first login.
- [ ] PostgreSQL port is not publicly reachable.
- [ ] HTTPS terminates in front of the API; Socket.IO upgrades work.
- [ ] `GET /health` is monitored.
- [ ] Database backups run and restores are tested.
- [ ] `npm run typecheck` and `npx vitest run` pass on the release commit.
- [ ] `flutter analyze` and `flutter test` pass after `flutter create .`.
- [ ] Release APK/AAB/IPA is built, signed and smoke-tested against production.
- [ ] Push notifications remain disabled unless FCM delivery is implemented.

## 9. Known environment limitations

The backend was developed and tested on Windows without a PostgreSQL server or
Docker. Automated tests use PGlite (embedded PostgreSQL) and an in-memory
realtime transport. Before a production launch:

1. Run the integration suite against a real PostgreSQL instance
   (`DATABASE_URL` + `npx vitest run test/integration.test.ts` with the test
   harness pointed at it, or replay the API with `curl`).
2. Run the socket suite against a running server and real database.
3. Build the mobile app as described above; the Dart source has not been
   compiled in this environment.
