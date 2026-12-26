# WeighIn (iOS)

Native iOS 16+ (Swift / SwiftUI) companion to the Android WeighIn smart body scale app, at full v1.0.3 feature and visual parity.

## Features

- **Deep Teal + Slate + Terracotta Theme**: Matches Android's exact Light and Dark palettes with System / Light / Dark `ThemeMode` switching.
- **First-Launch Onboarding & 3-Tab Navigation**: Guided profile setup (name, sex, age, editable `cm` / `ft+in` height, athlete mode, units, goal weight) followed by **Today**, **Trends**, and **History** tabs, with **Settings**, **Pair Scale**, **Diagnostics**, and **Privacy** pushed from the top bar and cards.
- **Real CoreBluetooth BLE Scale Drivers (4 Protocols)**:
  - **Vitafit / Fitdays** (`0xFFF0` / `0xFFF1` / `0xFFF2` with stream frame assembler & acknowledgments)
  - **Renpho / Yolanda** (`0xFFE0` / `0xFAF0` GATT notifications + passive broadcast advertisements)
  - **Standard Bluetooth SIG** Weight Scale Service (`0x181D` / `0x2A9D`) & Body Composition Service (`0x181B` / `0x2A9C`)
  - **Xiaomi Mi Scale 1 & Mi Body Composition Scale 2** (passive BLE broadcasts of 10 and 13 bytes)
- **Stabilization State Machine & Undo Toast**: `WeighInMachine` tracks live unstable readings → locked stable weight → BIA impedance → automatic save with a global **Undo** toast banner. Includes a hardware-free simulated weigh-in pipeline in **Pair Scale** and **Diagnostics**.
- **Interactive 5-Metric Trends**: Switch across **Weight**, **Body fat**, **Lean mass**, **Water**, and **BMI** across calendar-accurate timeframes (**1 Week** through **All Time**) with smoothed Gaussian regression curve, dashed goal line, and tap/drag scrub tooltip.
- **Body Composition & Goal Tracking**: Sun et al. (2003) NHANES III BIA equations (fat %, fat mass, lean mass, body water), BMI, Katch-McArdle BMR, weekly regression pace, and accurate Goal ETA (supporting both loss and gain goals).
- **History Editing & CSV Export/Import**: Month-grouped history with delta from previous reading, tap-to-edit sheet (weight, impedance, body fat %, date/time, note), swipe-to-delete with Undo, iOS Share Sheet CSV export (`time,weight_kg,impedance_ohm,body_fat_pct,lean_kg,water_kg,bmr_kcal,source,note`), and vendor-agnostic CSV import with UTF-8 BOM stripping and delimiter detection.
- **Optional Apple Health (HealthKit) Sync**: Write-only sync for weight and body fat (plus optional lean mass & BMI). A reading that is edited or deleted in the app changes in Apple Health too. Guarded by `HKHealthStore.isHealthDataAvailable()` so unsigned IPA builds compile and run cleanly; sharing itself needs a build signed with the HealthKit entitlement (`WeighIn.entitlements`).
- **Live BLE Diagnostics**: Real-time monospace advertisement and GATT packet inspector with copy and clear actions.

## Architecture

- `Sources/WeighInKit`: Pure Foundation library (`Models`, `DataFile` (keeps a copy and never overwrites data it could not read), `Trend`/`Analysis`, `MeasurementCsv`, `ScaleProtocols`, `WeighInMachine`, `WeighInRepository`).
- `Sources/WeighInApp`: SwiftUI iOS 16+ application (`WeighInTheme`, CoreBluetooth `ScaleManager`, `HealthKitSync`, `AppState`, and all screens).
- `Tests/WeighInKitTests`: Unit test suite covering `goalEtaMs`, trend smoothing, `BodyComposition`, `Units`, `MeasurementCsv`, `WeighInMachine`, all 4 BLE protocol decoders, repository CRUD/import/recalculate, and damaged data files.
- `Tests/WeighInUITests`: Goes through the app in the simulator and saves pictures of the screens. CI runs it on a normal and a small iPhone.

## Building & Testing

### Run Unit Tests
```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

### Build Unsigned iOS Release
```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun xcodebuild \
  -project WeighIn.xcodeproj \
  -scheme WeighIn \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
  build
```
