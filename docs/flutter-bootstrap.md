# Flutter Platform Bootstrap

The repository ships the Dart application and assets, but not the generated
`android/` and `ios/` folders. This is deliberate: they are normally produced
by the Flutter tool and must be generated on a machine with the SDK installed.
This guide produces a correct, release-ready platform shell for the app id
`com.ludogame.app`.

## 1. Generate the folders

```bash
cd app
flutter create . --platforms=android,ios --org com.ludogame
flutter pub get
```

Result: `android/`, `ios/` and the usual Flutter helper files. `lib/` and
`pubspec.yaml` are preserved. The generated Android id will be
`com.ludogame.ludo`; change it as follows.

## 2. Android

### 2.1 Application id and namespace

`android/app/build.gradle.kts` (Kotlin DSL, current Flutter):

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

If your template uses Groovy `android/app/build.gradle`, the same fields are
`namespace "com.ludogame.app"` and `applicationId "com.ludogame.app"`.

Move the activity:

```
android/app/src/main/kotlin/com/ludogame/app/MainActivity.kt
```

```kotlin
package com.ludogame.app

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity()
```

Delete the old `com/ludogame/ludo/` directory so the package names do not
collide.

### 2.2 Manifest

`android/app/src/main/AndroidManifest.xml`:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />

    <application
        android:label="Ludo"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data
                android:name="io.flutter.embedding.android.NormalTheme"
                android:resource="@style/NormalTheme" />
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />
    </application>
</manifest>
```

Notes:

- `INTERNET` is required in the **main** manifest. Flutter templates only add it
  to the debug/profile manifests, which is why release builds can fail without
  this line.
- Do not add cleartext traffic to a release build. For local development only,
  either pass an `http://` URL and temporarily add
  `android:usesCleartextTraffic="true"`, or add a debug-only network security
  config. Production must use HTTPS.
- Portrait-only is recommended for the board. If you want it, add
  `android:screenOrientation="portrait"` to the activity. Otherwise remove the
  orientation lock in Dart if you add one.

### 2.3 Signing

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA \
  -keysize 2048 -validity 10000 -alias upload
```

`android/key.properties`:

```properties
storePassword=your-store-password
keyPassword=your-key-password
keyAlias=upload
storeFile=../upload-keystore.jks
```

Kotlin DSL signing snippet:

```kotlin
import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}
```

`*.jks`, `*.keystore` and `key.properties` are already in `.gitignore`.

### 2.4 Network security for local dev (optional)

Create `android/app/src/debug/res/xml/network_security_config.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="true">10.0.2.2</domain>
        <domain includeSubdomains="true">localhost</domain>
        <domain includeSubdomains="true">192.168.0.0</domain>
    </domain-config>
</network-security-config>
```

Reference it from a debug manifest overlay rather than the main manifest.
Cleartext stays out of release builds.

## 3. iOS

Open `ios/Runner.xcworkspace` in Xcode after `flutter create .`.

1. Select the **Runner** target → General.
2. Display Name: `Ludo`.
3. Bundle Identifier: `com.ludogame.app`.
4. Minimum Deployments: iOS 13.0 (or the minimum required by your plugins).
5. Signing & Capabilities: choose your team; enable automatic signing for
   development.

`ios/Runner/Info.plist` essentials:

```xml
<key>CFBundleDisplayName</key>
<string>Ludo</string>
<key>CFBundleName</key>
<string>ludo</string>
<key>CFBundleIdentifier</key>
<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
```

For local HTTP development, add a **debug-only** ATS exception:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

Release builds should call an HTTPS API and ship no ATS exception. If you later
add push notifications, enable the Push Notifications capability and add the
`aps-environment` entitlement; the backend FCM variables alone do not deliver
notifications.

## 4. App metadata

- Name: **Ludo**
- Tagline: **Play Smart. Play Together.**
- Android application id: `com.ludogame.app`
- iOS bundle id: `com.ludogame.app`
- Version: from `pubspec.yaml` (`1.0.0+1`)
- Category: Games / Board
- No ads, purchases, wagering or loot boxes

Icons: generate a flat, solid-colour icon set from a simple mark (four coloured
quadrants or a die) and place them in `android/app/src/main/res/mipmap-*` and
`ios/Runner/Assets.xcassets/AppIcon.appiconset`. Avoid gradients and glow to
match the in-app design policy.

## 5. Server URL

Default resolution (`lib/core/config.dart`):

- Android emulator → `http://10.0.2.2:4000`
- Everything else → `http://localhost:4000`
- Override with `--dart-define=API_BASE_URL=...`
- Users can also change it under Settings → Server.

Examples:

```bash
# Emulator against a local backend
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:4000

# Physical device on the same Wi-Fi
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:4000

# Release
flutter build appbundle --release \
  --dart-define=API_BASE_URL=https://ludo.example.com
```

## 6. Verify the shell

```bash
flutter doctor -v
flutter analyze
flutter run
```

Then follow the manual QA checklist in [testing.md](testing.md). Pay particular
attention to the 6-player board on small screens and to the reconnect flow on a
physical device switching between Wi-Fi and mobile data.
