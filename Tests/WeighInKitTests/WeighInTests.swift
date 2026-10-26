import XCTest
@testable import WeighInKit

final class WeighInTests: XCTestCase {
    func testUnitsConversions() {
        // 80 kg to lb
        let lb = Units.toDisplay(kg: 80.0, system: .imperial)
        XCTAssertEqual(lb, 176.37, accuracy: 0.1)

        // Delta
        let plusDelta = Units.delta(kg: 0.5, system: .imperial)
        XCTAssertTrue(plusDelta.starts(with: "+1.1"))

        let minusDelta = Units.delta(kg: -0.5, system: .metric)
        XCTAssertEqual(minusDelta, "-0.5 kg")

        // Height
        let fi = Units.feetInches(cm: 180.34)
        XCTAssertEqual(fi.feet, 5)
        XCTAssertEqual(fi.inches, 11)
    }

    func testBodyCompositionBMI() {
        let bmi = BodyComposition.bmi(weightKg: 80.0, heightCm: 180.0)
        XCTAssertNotNil(bmi)
        XCTAssertEqual(bmi!, 24.69, accuracy: 0.05)
    }

    func testBodyCompositionEstimate() {
        let profile = BodyProfile(sex: .male, ageYears: 30, heightCm: 180.0)
        let est = BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 520, profile: profile)
        XCTAssertNotNil(est)
        XCTAssertGreaterThan(est!.fatPercent, 10.0)
        XCTAssertLessThan(est!.fatPercent, 30.0)
        XCTAssertGreaterThan(est!.leanMassKg, 50.0)
        XCTAssertGreaterThan(est!.bmrKcal, 1500.0)
    }

    func testTrendSmoothing() {
        let dayMs: Int64 = 86_400_000
        let baseTime = Int64(1_700_000_000_000)

        var samples = [Sample]()
        for i in 0..<14 {
            let noise = (i % 2 == 0) ? 0.8 : -0.8
            samples.append(Sample(timeMs: baseTime + Int64(i) * dayMs, value: 80.0 - Double(i) * 0.1 + noise))
        }

        let smoothed = Trend.smooth(samples: samples)
        XCTAssertEqual(smoothed.count, 14)

        // Smoothing should attenuate high-frequency zig-zag noise
        let rawVariance = zip(samples.dropFirst(), samples).map { abs($0.0.value - $0.1.value) }.reduce(0, +)
        let smoothedVariance = zip(smoothed.dropFirst(), smoothed).map { abs($0.0 - $0.1) }.reduce(0, +)
        XCTAssertLessThan(smoothedVariance, rawVariance)

        let slope = Trend.slopePerWeek(samples: samples)
        XCTAssertNotNil(slope)
        XCTAssertLessThan(slope!, 0.0) // downwards slope
    }

    func testRepositoryCRUD() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = WeighInRepository(baseDirectory: tempDir)

        XCTAssertFalse(repo.measurements.isEmpty)
        let initialCount = repo.measurements.count

        let newM = Measurement(weightKg: 79.5, source: "manual")
        repo.addMeasurement(newM)
        XCTAssertEqual(repo.measurements.count, initialCount + 1)

        repo.deleteMeasurement(id: newM.id)
        XCTAssertEqual(repo.measurements.count, initialCount)

        try? FileManager.default.removeItem(at: tempDir)
    }
}
