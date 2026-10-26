import SwiftUI
import Charts
#if canImport(WeighInKit)
import WeighInKit
#endif

public struct TrendsScreen: View {
    @EnvironmentObject var state: AppState

    public init() {}

    private var unit: UnitSystem {
        state.unitSystem
    }

    private var chartPoints: [TrendPoint] {
        let measurements = state.measurements
        let smoothed = state.smoothedTrend
        guard measurements.count == smoothed.count else { return [] }

        let count = measurements.count
        let startIndex = max(0, count - state.selectedTrendSpanDays)

        var points = [TrendPoint]()
        for i in startIndex..<count {
            let m = measurements[i]
            let trendKg = smoothed[i]
            let p = TrendPoint(
                date: m.date,
                rawWeight: Units.toDisplay(kg: m.weightKg, system: unit),
                trendWeight: Units.toDisplay(kg: trendKg, system: unit)
            )
            points.append(p)
        }
        return points
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Time Horizon Picker
                    Picker("Time Horizon", selection: $state.selectedTrendSpanDays) {
                        Text("30 Days").tag(30)
                        Text("60 Days").tag(60)
                        Text("90 Days").tag(90)
                        Text("All Time").tag(365)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    // Weekly Pace Banner
                    if let paceKg = state.weeklyPaceKg {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Weekly Pace")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text("\(Units.delta(kg: paceKg, system: unit)) / week")
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundColor(paceKg <= 0 ? .green : .orange)
                            }
                            Spacer()
                            Image(systemName: paceKg <= 0 ? "flame.fill" : "chart.line.uptrend.xyaxis")
                                .font(.title2)
                                .foregroundColor(paceKg <= 0 ? .orange : .blue)
                        }
                        .padding()
                        .background(Color(uiColor: .secondarySystemBackground))
                        .cornerRadius(14)
                        .padding(.horizontal)
                    }

                    // Main Trend Chart
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Weight & Trend Curve")
                                .font(.headline)
                            Spacer()
                            HStack(spacing: 12) {
                                Label("Readings", systemImage: "circle.fill")
                                    .font(.caption2)
                                    .foregroundColor(.blue.opacity(0.4))
                                Label("Trend", systemImage: "line.diagonal")
                                    .font(.caption2)
                                    .foregroundColor(.blue)
                            }
                        }
                        .padding(.horizontal)

                        if chartPoints.isEmpty {
                            Text("Not enough data to display trend.")
                                .foregroundColor(.secondary)
                                .padding()
                        } else {
                            Chart {
                                ForEach(chartPoints) { pt in
                                    PointMark(
                                        x: .value("Date", pt.date),
                                        y: .value("Weight", pt.rawWeight)
                                    )
                                    .foregroundStyle(Color.blue.opacity(0.35))
                                    .symbolSize(30)

                                    LineMark(
                                        x: .value("Date", pt.date),
                                        y: .value("Trend", pt.trendWeight)
                                    )
                                    .foregroundStyle(Color.blue)
                                    .lineStyle(StrokeStyle(lineWidth: 3))
                                }

                                if let goalKg = state.goalWeightKg {
                                    RuleMark(
                                        y: .value("Goal", Units.toDisplay(kg: goalKg, system: unit))
                                    )
                                    .foregroundStyle(Color.green)
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                                    .annotation(position: .top, alignment: .leading) {
                                        Text("Goal \(Units.weight(kg: goalKg, system: unit))")
                                            .font(.caption2)
                                            .foregroundColor(.green)
                                    }
                                }
                            }
                            .frame(height: 240)
                            .padding()
                            .background(Color(uiColor: .secondarySystemBackground))
                            .cornerRadius(16)
                            .padding(.horizontal)
                        }
                    }

                    // Multi-Period Change Cards
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ChangeCard(
                            title: "7-Day Trend Change",
                            deltaKg: state.change7DaysKg,
                            unit: unit
                        )

                        ChangeCard(
                            title: "30-Day Trend Change",
                            deltaKg: state.change30DaysKg,
                            unit: unit
                        )
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("Trends")
        }
    }
}

private struct TrendPoint: Identifiable {
    var id: Date { date }
    let date: Date
    let rawWeight: Double
    let trendWeight: Double
}

private struct ChangeCard: View {
    let title: String
    let deltaKg: Double?
    let unit: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)

            if let d = deltaKg {
                Text(Units.delta(kg: d, system: unit))
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(d <= 0 ? .green : .orange)
            } else {
                Text("--")
                    .font(.title3)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(12)
    }
}
