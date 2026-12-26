import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct TrendsView: View {
    @Environment(\.weighInPalette) private var palette
    @EnvironmentObject var state: AppState

    public init() {}

    private var s: AppSettings { state.settings }
    private var metric: Metric { state.selectedMetric }
    private var range: TrendRange { state.selectedRange }

    public var body: some View {
        let series = state.analysis.series(metric: metric, heightCm: s.heightCm)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let fromMs: Int64 = range.days.map { nowMs - Int64($0) * Trend.dayMsInt }
            ?? (series.samples.first?.timeMs ?? (nowMs - 30 * Trend.dayMsInt))
        let visible = series.between(fromMs: fromMs, toMs: nowMs)

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Trends")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(palette.onBackground)

                // Metric & Timeframe Dropdown Pickers (no parenthetical short labels)
                HStack(spacing: 10) {
                    // Metric dropdown
                    Menu {
                        ForEach(Metric.allCases, id: \.self) { m in
                            let enough = m == .weight || state.analysis.hasTrend(metric: m, heightCm: s.heightCm)
                            Button {
                                state.updateSettings { $0.trendsMetric = m.rawValue }
                            } label: {
                                if metric == m {
                                    Label(m.label, systemImage: "checkmark")
                                } else if enough {
                                    Text(m.label)
                                } else {
                                    Text("\(m.label) (Need 2+ readings)")
                                }
                            }
                            .disabled(!enough)
                        }
                    } label: {
                        DropdownChip(title: "Metric", value: metric.label)
                    }
                    .frame(maxWidth: .infinity)

                    // Timeframe dropdown
                    Menu {
                        ForEach(TrendRange.allCases, id: \.self) { r in
                            Button {
                                state.updateSettings { $0.trendsRange = r.rawValue }
                            } label: {
                                if range == r {
                                    Label(r.fullLabel, systemImage: "checkmark")
                                } else {
                                    Text(r.fullLabel)
                                }
                            }
                        }
                    } label: {
                        DropdownChip(title: "Range", value: range.fullLabel)
                    }
                    .frame(maxWidth: .infinity)
                }

                // Interactive Trend Chart Card
                SectionCard {
                    if visible.samples.isEmpty {
                        Text(
                            series.isEmpty
                                ? "No \(metric.label.lowercased()) readings yet."
                                : "No readings in this range."
                        )
                        .font(.body)
                        .foregroundColor(palette.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 40)
                    } else {
                        let toDisplay: (Double) -> Double = { v in
                            metric.isMass ? Units.toDisplay(kg: v, system: s.unitSystem) : v
                        }
                        let shown = visible.convert(toDisplay)
                        let goalValue: Double? = (metric == .weight) ? s.goalWeightKg.map(toDisplay) : nil

                        TrendChartView(
                            samples: shown.samples,
                            trend: shown.trend,
                            fromMs: fromMs,
                            toMs: max(nowMs, fromMs + Trend.dayMsInt),
                            height: 230,
                            goal: goalValue,
                            decimals: 1,
                            unit: metric.unitLabel(system: s.unitSystem),
                            compact: false
                        )

                        Text("Dots are single readings; the line is the trend, which smooths out water and food. Tap or drag the chart to inspect any reading.")
                            .font(.caption)
                            .foregroundColor(palette.onSurfaceVariant)
                    }
                }

                // Range Summary Card
                if !visible.samples.isEmpty {
                    RangeSummaryCard(
                        metric: metric,
                        units: s.unitSystem,
                        allSeries: series,
                        visibleSeries: visible,
                        days: range.days,
                        nowMs: nowMs
                    )
                }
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
    }
}

private struct DropdownChip: View {
    @Environment(\.weighInPalette) private var palette
    let title: String
    let value: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption2)
                    .foregroundColor(palette.onSurfaceVariant)
                Text(value)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(palette.onSurface)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.down")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(palette.onSurfaceVariant)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.surfaceContainerLow)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.outlineVariant, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

private struct RangeSummaryCard: View {
    @Environment(\.weighInPalette) private var palette
    let metric: Metric
    let units: UnitSystem
    let allSeries: Series
    let visibleSeries: Series
    let days: Int?
    let nowMs: Int64

    var body: some View {
        let values = visibleSeries.samples.map(\.value)
        let latestVal = values.last ?? 0.0
        let latestTrend = visibleSeries.trend.last ?? latestVal
        let average = values.reduce(0.0, +) / Double(max(1, values.count))
        let lowest = values.min() ?? 0.0
        let highest = values.max() ?? 0.0
        let change: Double? = {
            if let days {
                return Trend.changeOver(samples: allSeries.samples, trend: allSeries.trend, days: days, nowMs: nowMs)
            } else if visibleSeries.trend.count >= 2 {
                return visibleSeries.trend.last! - visibleSeries.trend.first!
            }
            return nil
        }()
        let pace = Trend.slopePerWeek(samples: allSeries.samples)

        SectionCard(title: "This range") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                StatTile(label: "Latest", value: metric.format(value: latestVal, system: units))
                StatTile(label: "Trend", value: metric.format(value: latestTrend, system: units))
                StatTile(label: "Change", value: change.map { metric.formatDelta(value: $0, system: units) } ?? "–")
                StatTile(label: "Average", value: metric.format(value: average, system: units))
                StatTile(label: "Lowest", value: metric.format(value: lowest, system: units))
                StatTile(label: "Highest", value: metric.format(value: highest, system: units))
                StatTile(label: "Pace", value: pace.map { metric.formatDelta(value: $0, system: units) + " / wk" } ?? "–")
                StatTile(label: "Readings", value: "\(values.count)")
            }

            if let days, change == nil {
                Text("Not enough history yet for a \(days)-day change.")
                    .font(.caption)
                    .foregroundColor(palette.onSurfaceVariant)
            }
        }
    }
}
