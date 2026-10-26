# WeighIn-Swift

Native iOS (Swift / SwiftUI) version of the Android WeighIn smart body scale tracking application.

## Overview
WeighIn-Swift provides a privacy-first body scale and composition tracker that cuts through day-to-day water weight fluctuations using mathematically rigorous locally weighted linear regression (Gaussian kernel smoothing).

### Key Capabilities
- **Gaussian Trend Smoothing**: Locally weighted linear regression eliminates phase lag and fits through the true center of daily readings without being distorted by fluid noise.
- **BIA Body Composition**: Dual-frequency BIA impedance estimation based on published scientific prediction equations (Sun SS et al. NHANES III and Katch-McArdle BMR).
- **Goal Tracking & Weekly Pace**: Real-time pace per week calculation and projected goal completion ETA date.
- **Interactive Trends Visualization**: Swift Charts comparing raw daily weigh-in points with the smooth regression curve and goal milestone threshold.
- **Bluetooth Scale Diagnostics**: Support for Standard Bluetooth Scale (0x181D), Xiaomi Mi Scale, Renpho / Yolanda, and Vitafit protocols with interactive simulation testing.
- **Flexible Units**: Full support for Imperial (lb, ft/in) and Metric (kg, cm) systems.
- **Offline & Atomic Persistence**: Complete local JSON storage and CSV export without cloud accounts required.

## Architecture
- `WeighInKit`: Mathematical smoothing models (`Trend`), BIA body composition algorithms (`BodyComposition`), units conversion (`Units`), and atomic storage repository (`WeighInRepository`).
- `WeighInApp`: Modern SwiftUI application for iOS 16+.

## Building & Testing
### Command Line SPM
```bash
swift test
```

### Xcode Build
```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun xcodebuild -project WeighIn.xcodeproj -scheme WeighIn -destination "generic/platform=iOS" -configuration Release build
```
