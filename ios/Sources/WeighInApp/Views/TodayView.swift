import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct TodayView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    public let onNavigate: (AppRoute) -> Void
    public let onOpenTrends: () -> Void

    @State private var showingAddSheet = false

    public init(onNavigate: @escaping (AppRoute) -> Void, onOpenTrends: @escaping () -> Void) {
        self.onNavigate = onNavigate
        self.onOpenTrends = onOpenTrends
    }

    private var s: AppSettings { state.settings }
    private var analysis: Analysis { state.analysis }

    private var liveScaleCard: some View {
        LiveScaleCard(
            paired: s.isScalePaired,
            scaleName: s.scaleName,
            units: s.unitSystem,
            onSetup: { onNavigate(.pair) }
        )
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                // Header
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WeighIn")
                            .font(.largeTitle)
                            .fontWeight(.bold)
                            .foregroundColor(palette.onBackground)
                        if !s.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text("Welcome back, \(s.name)")
                                .font(.caption)
                                .foregroundColor(palette.onSurfaceVariant)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.title2)
                            .foregroundColor(palette.primary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Add weigh-in")

                    Button {
                        onNavigate(.settings)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.title2)
                            .foregroundColor(palette.onSurface)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Settings")
                }
                .padding(.bottom, 2)

                // Without a scale it only offers to set one up, which must not push the readings off the screen.
                if s.isScalePaired || analysis.latest == nil { liveScaleCard }

                // Latest Reading & Body Composition
                if let latest = analysis.latest {
                    LatestWeightCard(
                        latest: latest,
                        previous: analysis.previous,
                        settings: s,
                        samples: analysis.weight.samples,
                        trend: analysis.weight.trend
                    )

                    if analysis.weight.samples.count >= 2 {
                        CompactChartCard(
                            settings: s,
                            samples: analysis.weight.samples,
                            trend: analysis.weight.trend,
                            onOpenTrends: onOpenTrends
                        )
                    }

                    if let goalKg = s.goalWeightKg, !analysis.weight.samples.isEmpty {
                        GoalProgressCard(
                            goalKg: goalKg,
                            units: s.unitSystem,
                            samples: analysis.weight.samples,
                            trend: analysis.weight.trend
                        )
                    }
                } else if s.isScalePaired {
                    SectionCard(title: "No weigh-ins yet") {
                        Text(
                            "Step on the scale with this screen open and your first reading will appear here. You can also tap + above to log one by hand."
                        )
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                    }
                }

                if !s.isScalePaired, analysis.latest != nil { liveScaleCard }

                // Apple Health Summary Card
                HealthSummaryCard(
                    settings: s,
                    isAvailable: state.healthSync.isAvailable,
                    pendingCount: state.pendingHealthCount,
                    lastSync: state.lastHealthSync,
                    onOpenSettings: { onNavigate(.settings) }
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(palette.background.ignoresSafeArea())
        .statusBarCover()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showingAddSheet) {
            MeasurementEditorSheet(existing: nil, unitSystem: s.unitSystem)
                .environmentObject(state)
        }
    }
}

// MARK: - Live Scale Card

private struct LiveScaleCard: View {
    @Environment(\.weighInPalette) private var palette
    /// Watched here, so that not the whole page is drawn again with every number from the scale.
    @EnvironmentObject private var scale: ScaleManager
    let paired: Bool
    let scaleName: String?
    let units: UnitSystem
    let onSetup: () -> Void

    @State private var pulse = false

    var body: some View {
        SectionCard {
            switch scale.state {
            case .weighing(let kg, let stable):
                liveReadingView(
                    number: Units.weightNumber(kg: kg, system: units),
                    unit: Units.weightUnit(system: units),
                    caption: stable ? "Locked in" : "Hold still…",
                    showProgress: !stable
                )

            case .measuring(let kg):
                liveReadingView(
                    number: Units.weightNumber(kg: kg, system: units),
                    unit: Units.weightUnit(system: units),
                    caption: "Measuring body composition. Keep standing still.",
                    showProgress: true
                )

            case .finished(let result):
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 34))
                        .foregroundColor(palette.extra.good)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Units.weight(kg: result.kg, system: units)) saved")
                            .font(.title3)
                            .fontWeight(.semibold)
                            .foregroundColor(palette.onSurface)
                        Text(
                            result.impedanceOhm == nil
                                ? "No body composition this time (the scale gave no impedance)."
                                : "Step off whenever you like."
                        )
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                    }
                }

            case .failed(let message):
                cardHeader(icon: "exclamationmark.triangle.fill", title: "That did not work")
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(palette.onSurfaceVariant)
                Button("Try again") { scale.acknowledge() }
                    .buttonStyle(.bordered)

            case .connecting:
                cardHeader(icon: "scalemass.fill", title: "Connecting to your scale…")
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(palette.primary)

            default:
                if !paired {
                    cardHeader(icon: "scalemass.fill", title: "Connect your scale")
                    Text("Pair it once and every weigh-in lands here by itself, with no account and no cloud in between.")
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Supported scales")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(palette.primary)
                        Text(
                            "• Vitafit / Fitdays (VT701, Senssun, Runstar, Wellue)\n" +
                            "• Renpho / Yolanda (Elis, QN-Scale, ES series)\n" +
                            "• Xiaomi Mi Scale (Scale 1 & Body Composition Scale 2)\n" +
                            "• Standard Bluetooth SIG scales (Beurer, Sanitas, A&D, Omron)"
                        )
                        .font(.caption)
                        .foregroundColor(palette.onSurface)

                        Text("Other scales")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(palette.primary)
                            .padding(.top, 4)
                        Text(
                            "Other Bluetooth scales using open or standard BLE protocols may connect automatically. You can inspect live Bluetooth traffic via Diagnostics in Settings."
                        )
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceContainerHigh)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button("Set up scale", action: onSetup)
                        .buttonStyle(FilledButtonStyle())
                } else if case .needsPermission = scale.state {
                    cardHeader(icon: "antenna.radiowaves.left.and.right.slash", title: "Bluetooth permission needed")
                    Text("WeighIn needs Bluetooth access to find your scale. Turn it on in the Settings app.")
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                    OpenSettingsButton()
                } else if case .unsupported = scale.state {
                    cardHeader(icon: "antenna.radiowaves.left.and.right.slash", title: "No Bluetooth on this device")
                    Text("Your scale can't be reached from here. You can tap + above to log a weigh-in by hand.")
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                } else if case .bluetoothOff = scale.state {
                    cardHeader(icon: "antenna.radiowaves.left.and.right.slash", title: "Bluetooth is off")
                    Text("Turn Bluetooth on in Control Center or Settings so your scale can reach this phone.")
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                } else {
                    waitingView
                }
            }
        }
    }

    private func cardHeader(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(palette.primary)
            Text(title)
                .font(.headline)
                .fontWeight(.semibold)
                .foregroundColor(palette.onSurface)
        }
    }

    private var waitingView: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(palette.primary.opacity(0.32))
                    .frame(width: 52, height: 52)
                    .scaleEffect(pulse ? 1.0 : 0.55)
                    .opacity(pulse ? 0.0 : 1.0)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)

                Image(systemName: "scalemass.fill")
                    .font(.title2)
                    .foregroundColor(palette.primary)
            }
            .frame(width: 52, height: 52)
            .onAppear { pulse = true }

            VStack(alignment: .leading, spacing: 3) {
                Text("Step on the scale")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundColor(palette.onSurface)
                Text(
                    "Bare feet, then stay still until it finishes."
                        + (scaleName.map { " Listening for \($0)." } ?? "")
                )
                .font(.subheadline)
                .foregroundColor(palette.onSurfaceVariant)
            }
        }
    }

    private func liveReadingView(number: String, unit: String, caption: String, showProgress: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(number)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundColor(palette.primary)
                Text(unit)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(palette.onSurface)
            }
            Text(caption)
                .font(.subheadline)
                .foregroundColor(palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
            if showProgress {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(palette.primary)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Latest Weight & Body Composition Hero Card

private struct LatestWeightCard: View {
    @Environment(\.weighInPalette) private var palette
    @Environment(\.dynamicTypeSize) private var textSize
    let latest: Measurement
    let previous: Measurement?
    let settings: AppSettings
    let samples: [Sample]
    let trend: [Double]

    private var u: UnitSystem { settings.unitSystem }

    var body: some View {
        SectionCard {
            // Hero Weight Row
            HStack(alignment: .bottom) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Units.weightNumber(kg: latest.weightKg, system: u))
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .foregroundColor(palette.onSurface)
                    Text(Units.weightUnit(system: u))
                        .font(.title2)
                        .fontWeight(.medium)
                        .foregroundColor(palette.onSurface)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(WeighInFormatters.relativeTime(latest.timeMs))
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                    Text(WeighInFormatters.formatTime(latest.timeMs))
                        .font(.caption)
                        .foregroundColor(palette.onSurfaceVariant)
                }
            }

            // Delta Chips
            let weekDelta = Trend.changeOver(samples: samples, trend: trend, days: 7, nowMs: latest.timeMs)
            if previous != nil || weekDelta != nil {
                let chips = Group {
                    if let prev = previous {
                        DeltaChip(
                            text: "\(Units.delta(kg: latest.weightKg - prev.weightKg, system: u)) since last",
                            delta: latest.weightKg - prev.weightKg
                        )
                    }
                    if let week = weekDelta {
                        DeltaChip(
                            text: "\(Units.delta(kg: week, system: u)) 7-day trend",
                            delta: week
                        )
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips }
                    VStack(alignment: .leading, spacing: 6) { chips }
                }
            }

            if let trendNow = trend.last {
                Text("Trend weight \(Units.weight(kg: trendNow, system: u))")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(palette.primary)
            }

            // 6-Tile Body Composition Grid (2 rows x 3 columns, including BMR / Resting burn)
            let bmi = BodyComposition.bmi(weightKg: latest.weightKg, heightCm: settings.heightCm)
            let bmrText: String = latest.bmrKcal.map {
                let nf = NumberFormatter()
                nf.numberStyle = .decimal
                let formatted = nf.string(from: NSNumber(value: Int($0.rounded()))) ?? "\(Int($0.rounded()))"
                return "\(formatted) kcal"
            } ?? "–"

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: textSize.isAccessibilitySize ? 1 : (textSize > .xLarge ? 2 : 3)),
                spacing: 12
            ) {
                StatTile(
                    label: "Body fat",
                    value: latest.fatPercent.map { String(format: "%.1f%%", $0) } ?? "–"
                )
                StatTile(
                    label: "Fat mass",
                    value: latest.fatMassKg.map { Units.weight(kg: $0, system: u) } ?? "–"
                )
                StatTile(
                    label: "Lean mass",
                    value: latest.leanKg.map { Units.weight(kg: $0, system: u) } ?? "–"
                )
                StatTile(
                    label: "Water",
                    value: latest.waterPercent.map { String(format: "%.1f%%", $0) } ?? "–"
                )
                StatTile(
                    label: "BMI",
                    value: bmi.map { String(format: "%.1f", $0) } ?? "–"
                )
                StatTile(
                    label: "BMR",
                    value: bmrText
                )
            }
            .padding(.top, 4)

            if latest.fatPercent != nil {
                Text(
                    "Body composition is estimated from the scale's impedance reading. It is best for watching change over weeks, not exact single values."
                )
                .font(.caption)
                .foregroundColor(palette.onSurfaceVariant)
            }
        }
    }
}

private struct DeltaChip: View {
    @Environment(\.weighInPalette) private var palette
    let text: String
    let delta: Double

    var body: some View {
        let accent = abs(delta) < 0.05
            ? palette.onSurfaceVariant
            : (delta < 0 ? palette.extra.good : palette.extra.warn)
        Text(text)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundColor(accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent.opacity(0.14))
            .clipShape(Capsule())
            .lineLimit(1)
    }
}

// MARK: - Compact 30-Day Trend Preview Card

private struct CompactChartCard: View {
    @Environment(\.weighInPalette) private var palette
    let settings: AppSettings
    let samples: [Sample]
    let trend: [Double]
    let onOpenTrends: () -> Void

    var body: some View {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let cutoff = nowMs - 30 * Trend.dayMsInt
        let recentIndices = samples.indices.filter { samples[$0].timeMs >= cutoff }
        let idx = recentIndices.count >= 2 ? recentIndices : Array(samples.indices)
        let fromMs = samples[idx.first!].timeMs
        let toMs = max(samples[idx.last!].timeMs, fromMs + Trend.dayMsInt)
        let shownSamples = idx.map { Sample(timeMs: samples[$0].timeMs, value: Units.toDisplay(kg: samples[$0].value, system: settings.unitSystem)) }
        let shownTrend = idx.map { Units.toDisplay(kg: trend[$0], system: settings.unitSystem) }

        Button(action: onOpenTrends) {
            SectionCard {
                HStack {
                    Text(fromMs >= nowMs - 31 * Trend.dayMsInt ? "Last 30 days" : "All readings")
                        .font(.headline)
                        .fontWeight(.semibold)
                        .foregroundColor(palette.onSurface)
                    Spacer()
                    Text("Trends")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(palette.primary)
                }
                TrendChartView(
                    samples: shownSamples,
                    trend: shownTrend,
                    fromMs: fromMs,
                    toMs: toMs,
                    height: 145,
                    unit: Units.weightUnit(system: settings.unitSystem),
                    compact: true
                )
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Goal Progress Card

private struct GoalProgressCard: View {
    @Environment(\.weighInPalette) private var palette
    let goalKg: Double
    let units: UnitSystem
    let samples: [Sample]
    let trend: [Double]

    var body: some View {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let start = samples.first!.value
        let current = trend.last ?? samples.last!.value
        let total = goalKg - start
        let slope = Trend.slopePerWeek(samples: samples)
        let eta = Trend.goalEtaMs(currentTrend: current, goal: goalKg, slopePerWeek: slope, nowMs: nowMs)
        let remaining = goalKg - current
        let isThere = abs(remaining) < 0.2
        let progress: Double = isThere || abs(total) < 0.05 ? 1.0 : min(max((current - start) / total, 0.0), 1.0)

        let statusText: String = {
            if isThere {
                return "You are at your goal."
            } else if let eta {
                return "\(Units.weight(kg: abs(remaining), system: units)) to go. At the current pace, around \(WeighInFormatters.formatShort(eta, withYear: true))."
            } else if slope == nil {
                return "\(Units.weight(kg: abs(remaining), system: units)) to go. A few more weeks of readings will show your pace."
            } else {
                return "\(Units.weight(kg: abs(remaining), system: units)) to go. The trend is not moving toward the goal right now."
            }
        }()

        SectionCard(title: "Goal \(Units.weight(kg: goalKg, system: units))") {
            ProgressView(value: progress)
                .tint(palette.extra.goal)
            Text(statusText)
                .font(.subheadline)
                .foregroundColor(palette.onSurfaceVariant)
        }
    }
}

// MARK: - Apple Health Summary Card

private struct HealthSummaryCard: View {
    @Environment(\.weighInPalette) private var palette
    let settings: AppSettings
    let isAvailable: Bool
    let pendingCount: Int
    let lastSync: HealthSyncOutcome?
    let onOpenSettings: () -> Void

    var body: some View {
        Button(action: onOpenSettings) {
            SectionCard(title: "Apple Health") {
                if !isAvailable && !settings.healthKitEnabled {
                    Text("Apple Health is not available on this device.")
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                } else if !settings.healthKitEnabled {
                    Text("Not shared yet. Turn it on in Settings to copy your weigh-ins to Apple Health.")
                        .font(.subheadline)
                        .foregroundColor(palette.onSurfaceVariant)
                    Text("Set up sharing")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(palette.primary)
                        .padding(.top, 2)
                } else {
                    let status: String = {
                        if let err = lastSync?.error {
                            return "Sharing is on, but the last sync failed: \(err)"
                        } else if pendingCount > 0 {
                            return "Sharing is on. \(pendingCount) change\(pendingCount == 1 ? "" : "s") waiting to be sent."
                        } else if let last = lastSync {
                            return "Sharing is on. Everything is sent (\(WeighInFormatters.relativeTime(last.atMs)))."
                        } else {
                            return "Sharing is on. Everything is sent."
                        }
                    }()
                    Text(status)
                        .font(.subheadline)
                        .foregroundColor(lastSync?.error != nil ? palette.error : palette.onSurfaceVariant)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Opens this app's page in the Settings app, where its permissions are.
struct OpenSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.bordered)
    }
}
