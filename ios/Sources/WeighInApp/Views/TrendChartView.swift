import SwiftUI
#if canImport(WeighInKit)
import WeighInKit
#endif

/// Interactive chart displaying raw readings as dots, smoothed trend curve, optional dashed goal line,
/// nice gridlines, and tap/drag scrub tooltip. Fully compatible with iOS 16+.
public struct TrendChartView: View {
    @Environment(\.weighInPalette) private var palette

    public let samples: [Sample]
    public let trend: [Double]
    public let fromMs: Int64
    public let toMs: Int64
    public let height: CGFloat
    public let goal: Double?
    public let decimals: Int
    public let unit: String
    public let compact: Bool

    @State private var selectedIndex: Int? = nil

    public init(
        samples: [Sample],
        trend: [Double],
        fromMs: Int64,
        toMs: Int64,
        height: CGFloat = 220,
        goal: Double? = nil,
        decimals: Int = 1,
        unit: String = "",
        compact: Bool = false
    ) {
        self.samples = samples
        self.trend = trend
        self.fromMs = fromMs
        self.toMs = toMs
        self.height = height
        self.goal = goal
        self.decimals = decimals
        self.unit = unit
        self.compact = compact
    }

    private var leftPadding: CGFloat { compact ? 4 : 44 }
    private var rightPadding: CGFloat { 8 }
    private var topPadding: CGFloat { 12 }
    private var bottomPadding: CGFloat { compact ? 6 : 24 }

    public var body: some View {
        GeometryReader { geo in
            let chartW = max(1, geo.size.width - leftPadding - rightPadding)
            let range = computeRange()
            let spanMs = Double(max(1, toMs - fromMs))

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let w = max(1, size.width - leftPadding - rightPadding)
                    let h = max(1, size.height - topPadding - bottomPadding)

                    func xPos(_ t: Int64) -> CGFloat {
                        leftPadding + CGFloat(Double(t - fromMs) / spanMs) * w
                    }
                    func yPos(_ v: Double) -> CGFloat {
                        let frac = (v - range.lo) / max(1e-9, range.hi - range.lo)
                        return topPadding + CGFloat(1.0 - frac) * h
                    }

                    // Horizontal gridlines & Y labels
                    if !compact {
                        var v = range.lo
                        var guardCount = 0
                        while v <= range.hi + range.step * 1e-6 && guardCount < 20 {
                            let yy = yPos(v)
                            var gridPath = Path()
                            gridPath.move(to: CGPoint(x: leftPadding, y: yy))
                            gridPath.addLine(to: CGPoint(x: leftPadding + w, y: yy))
                            ctx.stroke(gridPath, with: .color(palette.outlineVariant), lineWidth: 1)

                            let labelText = Text(Self.formatAxis(v, step: range.step))
                                .font(.system(size: 10))
                                .foregroundColor(palette.onSurfaceVariant)
                            ctx.draw(
                                ctx.resolve(labelText),
                                at: CGPoint(x: leftPadding - 6, y: yy),
                                anchor: .trailing
                            )
                            v += range.step
                            guardCount += 1
                        }

                        // X-axis date labels
                        let spanDays = spanMs / 86_400_000.0
                        // "Oct 2025" needs more room than "Oct 3".
                        let count = spanDays > 400 ? (w > 340 ? 4 : 3) : (w > 340 ? 5 : 4)
                        for i in 0...count {
                            let t = fromMs + Int64(Double(toMs - fromMs) * Double(i) / Double(count))
                            let text = spanDays > 400 ? WeighInFormatters.formatMonthYear(t) : WeighInFormatters.formatShort(t)
                            let resolved = ctx.resolve(
                                Text(text).font(.system(size: 10)).foregroundColor(palette.onSurfaceVariant)
                            )
                            let cx = leftPadding + w * CGFloat(i) / CGFloat(count)
                            let anchor: UnitPoint = (i == 0) ? .topLeading : (i == count ? .topTrailing : .top)
                            ctx.draw(resolved, at: CGPoint(x: cx, y: size.height - bottomPadding + 5), anchor: anchor)
                        }
                    }

                    // Dashed goal line
                    if let goal {
                        let gy = yPos(goal)
                        var goalPath = Path()
                        goalPath.move(to: CGPoint(x: leftPadding, y: gy))
                        goalPath.addLine(to: CGPoint(x: leftPadding + w, y: gy))
                        ctx.stroke(
                            goalPath,
                            with: .color(palette.extra.goal),
                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                        )
                    }

                    // Raw reading dots
                    let dotR: CGFloat = compact ? 2.2 : 3.2
                    for s in samples {
                        let cx = xPos(s.timeMs)
                        let cy = yPos(s.value)
                        let rect = CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(palette.extra.dots.opacity(0.6)))
                    }

                    // Smoothed trend curve
                    if samples.count >= 2 && samples.count == trend.count {
                        var path = Path()
                        for i in samples.indices {
                            let pt = CGPoint(x: xPos(samples[i].timeMs), y: yPos(trend[i]))
                            if i == 0 {
                                path.move(to: pt)
                            } else {
                                path.addLine(to: pt)
                            }
                        }
                        ctx.stroke(
                            path,
                            with: .color(palette.extra.trend),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Active selection crosshair & point highlight
                    if !compact, let idx = selectedIndex, idx >= 0, idx < samples.count {
                        let s = samples[idx]
                        let px = xPos(s.timeMs)
                        let py = yPos(s.value)
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: px, y: topPadding))
                        vLine.addLine(to: CGPoint(x: px, y: topPadding + h))
                        ctx.stroke(vLine, with: .color(palette.onSurfaceVariant.opacity(0.45)), lineWidth: 1)

                        let r: CGFloat = 5.0
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                            with: .color(palette.extra.trend)
                        )
                    }
                }

                // Floating scrub tooltip
                if !compact, let idx = selectedIndex, idx >= 0, idx < samples.count, idx < trend.count {
                    let s = samples[idx]
                    let px = leftPadding + CGFloat(Double(s.timeMs - fromMs) / spanMs) * chartW
                    let unitSuffix = unit.isEmpty ? "" : " \(unit)"
                    let rawStr = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), s.value)
                    let trendStr = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), trend[idx])

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(spanMs > 330 * 86_400_000.0 ? WeighInFormatters.formatDayWithYear(s.timeMs) : WeighInFormatters.formatDay(s.timeMs))  \(rawStr)\(unitSuffix)")
                            .font(.caption2)
                            .fontWeight(.semibold)
                        Text("trend \(trendStr)\(unitSuffix)")
                            .font(.caption2)
                            .opacity(0.85)
                    }
                    .foregroundColor(palette.inverseOnSurface)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(palette.inverseSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .position(
                        x: min(max(px, 96), max(96, geo.size.width - 96)),
                        y: topPadding + 18
                    )
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            // From a distance on, so that a drag up or down over the chart still scrolls the page.
            .gesture(DragGesture(minimumDistance: 15).onChanged { select(at: $0.location.x, chartW: chartW, spanMs: spanMs) })
            .simultaneousGesture(SpatialTapGesture().onEnded { select(at: $0.location.x, chartW: chartW, spanMs: spanMs) })
            // On the Today page the whole card is a button.
            .allowsHitTesting(!compact)
            .onChange(of: samples.count) { _ in selectedIndex = nil }
            .onChange(of: fromMs) { _ in selectedIndex = nil }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary)
    }

    private func select(at x: CGFloat, chartW: CGFloat, spanMs: Double) {
        let frac = Double((x - leftPadding) / chartW)
        let targetT = fromMs + Int64(min(max(frac, 0.0), 1.0) * spanMs)
        selectedIndex = samples.indices.min { a, b in
            abs(samples[a].timeMs - targetT) < abs(samples[b].timeMs - targetT)
        }
    }

    private var spokenSummary: String {
        guard let first = trend.first, let last = trend.last else { return "Chart without readings" }
        func text(_ v: Double) -> String { "\(WeighInFormatters.plain(v, decimals: decimals)) \(unit)" }
        return "Chart of \(samples.count) readings. The trend goes from \(text(first)) to \(text(last))."
    }

    private func computeRange() -> (lo: Double, hi: Double, step: Double) {
        var values = samples.map(\.value) + trend
        if let goal { values.append(goal) }
        return Self.niceRange(min: values.min() ?? 0.0, max: values.max() ?? 1.0)
    }

    private static func formatAxis(_ v: Double, step: Double) -> String {
        String(format: "%.\(WeighInFormatters.axisDecimals(step: step))f", locale: Locale(identifier: "en_US_POSIX"), v)
    }

    private static func niceRange(min minV: Double, max maxV: Double) -> (lo: Double, hi: Double, step: Double) {
        var lo = minV
        var hi = maxV
        if hi - lo < 1e-9 {
            lo -= 1.0
            hi += 1.0
        }
        let pad = (hi - lo) * 0.12
        lo -= pad
        hi += pad
        let rough = (hi - lo) / 4.0
        let base = pow(10.0, floor(log10(max(rough, 1e-9))))
        let step = [1.0, 2.0, 2.5, 5.0, 10.0].map { $0 * base }.first { $0 >= rough } ?? base
        return (floor(lo / step) * step, ceil(hi / step) * step, step)
    }
}
