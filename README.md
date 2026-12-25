# WeighIn

A privacy-first Android and iOS app for Bluetooth body-fat smart scales (**Vitafit / Fitdays**, **Renpho / Yolanda**, **Xiaomi Mi Scale**, and **Standard Bluetooth SIG** scales) that talks to the scale directly (no account, no cloud) and syncs weigh-ins with **Google Health** (via Health Connect on Android) or **Apple Health** (via HealthKit on iOS).

- **Android** (`app/`): Kotlin, Jetpack Compose, Room, DataStore. Package `com.naryzach.weighin` (debug builds: `.debug`).
- **iOS** (`ios/`): Swift 5.9, SwiftUI (iOS 16+), CoreBluetooth, HealthKit. Bundle ID `com.ryangustafson.WeighIn`. See [ios/README.md](ios/README.md) for iOS build and test commands.

<p>
  <img src="docs/play-store/screenshots/01-home.png" alt="Home" width="200">
  <img src="docs/play-store/screenshots/03-trends.png" alt="Trends" width="200">
  <img src="docs/play-store/screenshots/02-history.png" alt="History" width="200">
  <img src="docs/play-store/screenshots/05-add-entry.png" alt="Add an entry" width="200">
  <img src="docs/play-store/screenshots/04-settings-sync.png" alt="Settings and sync" width="200">
</p>

## What it does

- **Step on the scale and it lands in the app.** With the app open and a scale paired, it listens for the scale to wake
  up, connects, shows the live weight, "locks in", then measures impedance and saves the reading. A snackbar offers Undo.
- **Today / Trends / History.** Latest reading with body fat, fat mass, lean mass, water, BMI and resting burn; a
  smoothed trend line (the "Hacker's Diet" exponential average, so water and food swings do not drive you mad), a
  regression-based pace per week and a goal ETA; 1W to All ranges for weight, body fat, lean mass, water and BMI;
  scrub the chart to read a point; add, edit and delete readings by hand.
- **Google Health.** Writes weight and body fat percentage to Health Connect (optionally lean mass, body water and
  resting burn for other apps). Edits and deletes follow. See "Google Health" below.
- **Data is yours.** CSV export; CSV import that understands other apps' spreadsheets (finds the date, weight with kg or
  lb in the header, body fat); Android's own backup carries the database to a new phone.
- **Diagnostics.** Raw Bluetooth log (every frame in and out, the services the scale offers) and a simulated
  weigh-in that runs the real pipeline without a scale.

## How the scale talks (and why the numbers differ from the Vitafit app)

The scale only measures **weight** and **whole-body impedance**. Fat, water and the rest are calculated by the phone.
WeighIn uses published equations (Sun et al. 2003 for fat-free mass and body water, Katch-McArdle for resting burn);
the Vitafit app uses its own undisclosed formulas, so **body-fat numbers will not match the Vitafit app**. Weight will.
Impedance moves with hydration, food and exercise: trust the trend over weeks, not one reading.

Protocol (`core/VitafitProtocol.kt`): GATT service `0xFFF0`, notifications on `0xFFF1`, writes to `0xFFF2`; frames
`[5A|A5][len][26][type][data...][xor][AA]`; type `0x10` is live weight (flag 2 = stable), the phone acknowledges the
stable weight, then type `0x11` carries the impedance. This is the Vitafit **VT701** as decoded by the
[openScale](https://github.com/oliexdev/openScale) project from a Bluetooth capture; the code here is independent.
Other Vitafit models may differ.

## Google Health

Google Health (the Fitbit app, renamed May 2026) reads **only weight and body fat percentage** from Health Connect. Lean
mass, body water and resting burn go to Health Connect for other apps if you switch that on, but Google Health ignores
them. After turning on sharing in WeighIn, finish on the Google side: Google Health > Connections > Partner apps >
Health Connect sync, and allow Weight and Body fat.

Records are keyed `weighin-<id>-<type>` with the measurement's revision as the version, so edits replace and deletes
remove. WeighIn only writes; it never reads from Health Connect.

## Build

```
gradlew.bat :app:testDebugUnitTest :app:assembleRelease :app:assembleDebug
```

Use JDK 21 (set `JAVA_HOME` if it is not the default); on Linux or macOS run `sh ./gradlew` instead of `gradlew.bat`.
Android Gradle Plugin 9.4, Gradle 9.6, Kotlin 2.2, compileSdk 36, minSdk 26, Health Connect client 1.1.0. The release
APK is signed with the debug key for sideloading. The 64 unit tests cover the protocol, the weigh-in state machine,
body composition, trend math, CSV and units.

## Checking a real scale from the PC

Needs Python 3 (on Windows `py` works in place of `python`).

```
python -m pip install bleak
python tools/scale_probe.py --selftest   # frame code, no Bluetooth
python tools/scale_probe.py              # step on the scale; it connects and runs a weigh-in, log in tools/probe-logs/
python tools/scale_probe.py --scan       # list nearby BLE devices (stand on the scale to spot a differently named one)
```

## Verified and not verified

Verified: unit tests; the full app on an Android 15 emulator (onboarding, simulated weigh-in through the real
frame pipeline, saving, Health Connect permission flow, weight records appearing in Health Connect, edit, delete and
undo reaching Health Connect, CSV import, charts, dark theme); the PC Bluetooth scan.

**Not verified: a real Vitafit scale.** The Bluetooth conversation has never run against hardware here (the emulator has
no Bluetooth LE). The Google Health app side of the sync is also untested. If pairing fails, Diagnostics shows what the
scale actually offers.

Not built: background listening (the app must be open to hear the scale), several people on one scale, scale
history/offline storage (the VT701 handler does not document it), the scale's own unit and user settings.
