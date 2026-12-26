import XCTest
@testable import WeighInKit

final class WeighInTests: XCTestCase {
    private let dayMs: Int64 = 86_400_000

    // MARK: - Units

    func testUnitsConversionsAndFormatting() {
        let lb = Units.toDisplay(kg: 80.0, system: .imperial)
        XCTAssertEqual(lb, 176.37, accuracy: 0.1)

        XCTAssertEqual(Units.fromDisplay(value: lb, system: .imperial), 80.0, accuracy: 0.01)

        let plusDelta = Units.delta(kg: 0.5, system: .imperial)
        XCTAssertTrue(plusDelta.hasPrefix("+1.1"))

        let minusDelta = Units.delta(kg: -0.5, system: .metric)
        XCTAssertEqual(minusDelta, "-0.5 kg")

        // Near-zero delta has no sign
        XCTAssertEqual(Units.delta(kg: -0.01, system: .metric), "0.0 kg")
        XCTAssertEqual(Units.delta(kg: 0.0, system: .imperial), "0.0 lb")

        // Height conversions
        let fi = Units.feetInches(cm: 180.34)
        XCTAssertEqual(fi.feet, 5)
        XCTAssertEqual(fi.inches, 11)
        XCTAssertEqual(Units.cmFromFeetInches(feet: 5, inches: 11), 180.34, accuracy: 0.01)
        XCTAssertEqual(Units.height(cm: 180.34, system: .imperial), "5'11\"")
        XCTAssertEqual(Units.height(cm: 180.0, system: .metric), "180 cm")
    }

    // MARK: - Body Composition

    func testBodyCompositionExactEquations() {
        let man = BodyProfile(sex: .male, ageYears: 35, heightCm: 180.0)
        let woman = BodyProfile(sex: .female, ageYears: 35, heightCm: 165.0)

        // Typical man: H^2/R = 64.8; FFM = -10.68 + 0.65*64.8 + 0.26*80 + 0.02*500 = 62.24 kg
        let mc = BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 500, profile: man)
        XCTAssertNotNil(mc)
        XCTAssertEqual(mc!.leanMassKg, 62.24, accuracy: 0.01)
        XCTAssertEqual(mc!.fatPercent, 22.2, accuracy: 0.1)
        XCTAssertEqual(mc!.fatMassKg, 80.0 - 62.24, accuracy: 0.01)
        XCTAssertEqual(mc!.bmrKcal, 370.0 + 21.6 * 62.24, accuracy: 0.5)
        XCTAssertEqual(mc!.waterKg, 44.54, accuracy: 0.02)
        XCTAssertEqual(mc!.waterPercent, 55.7, accuracy: 0.1)

        // Typical woman: H^2/R = 27225/560 = 48.62; FFM = -9.53 + 0.69*48.62 + 0.17*62 + 0.02*560 = 45.77 kg
        let wc = BodyComposition.estimate(weightKg: 62.0, impedanceOhm: 560, profile: woman)
        XCTAssertNotNil(wc)
        XCTAssertEqual(wc!.leanMassKg, 45.77, accuracy: 0.02)
        XCTAssertEqual(wc!.fatPercent, 26.2, accuracy: 0.2)

        // Higher impedance at same weight => higher body fat %
        let low = BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 420, profile: man)!.fatPercent
        let high = BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 560, profile: man)!.fatPercent
        XCTAssertGreaterThan(high, low)

        // Invalid inputs
        XCTAssertNil(BodyComposition.estimate(weightKg: 80.0, impedanceOhm: nil, profile: man))
        XCTAssertNil(BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 20, profile: man))
        XCTAssertNil(BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 5000, profile: man))
        XCTAssertNil(BodyComposition.estimate(weightKg: 0.0, impedanceOhm: 500, profile: man))
        XCTAssertNil(BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 500, profile: BodyProfile(sex: .male, ageYears: 35, heightCm: 60.0)))
        XCTAssertNil(BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 500, profile: BodyProfile(sex: .male, ageYears: 3, heightCm: 180.0)))
        XCTAssertNil(BodyComposition.estimate(weightKg: 50.0, impedanceOhm: 160, profile: man))

        // BMI
        XCTAssertEqual(BodyComposition.bmi(weightKg: 80.0, heightCm: 180.0)!, 24.69, accuracy: 0.05)
        XCTAssertNil(BodyComposition.bmi(weightKg: 80.0, heightCm: 0.0))

        // Athlete mode lowers estimated body fat by 2 percentage points
        let athlete = BodyProfile(sex: .male, ageYears: 35, heightCm: 180.0, isAthlete: true)
        let ac = BodyComposition.estimate(weightKg: 80.0, impedanceOhm: 500, profile: athlete)
        XCTAssertNotNil(ac)
        XCTAssertEqual(ac!.fatPercent, mc!.fatPercent - 2.0, accuracy: 0.05)
    }

    // MARK: - Trend & Goal ETA

    func testTrendSmoothingAndSlope() {
        let baseTime: Int64 = 1_700_000_000_000

        // Flat series stays flat
        let flat = (0..<4).map { Sample(timeMs: Int64($0) * dayMs, value: 80.0) }
        XCTAssertEqual(Trend.smooth(samples: flat), [80.0, 80.0, 80.0, 80.0])

        // Single spike attenuated
        let spike = [80.0, 80.0, 82.0, 80.0].enumerated().map { Sample(timeMs: Int64($0.offset) * dayMs, value: $0.element) }
        let spikeTrend = Trend.smooth(samples: spike)
        XCTAssertLessThan(spikeTrend[2], 81.0)
        XCTAssertGreaterThan(spikeTrend[2], 80.0)

        // Steady loss slope = -0.7 kg/week
        let steady = (0...30).map { Sample(timeMs: baseTime + Int64($0) * dayMs, value: 90.0 - Double($0) * 0.1) }
        let slope = Trend.slopePerWeek(samples: steady)
        XCTAssertNotNil(slope)
        XCTAssertEqual(slope!, -0.7, accuracy: 1e-6)

        // Change over 14 days
        let longSeries = (0...120).map { Sample(timeMs: Int64($0) * dayMs, value: 100.0 - Double($0) * 0.2) }
        let longTrend = Trend.smooth(samples: longSeries)
        let change14 = Trend.changeOver(samples: longSeries, trend: longTrend, days: 14, nowMs: 120 * dayMs)
        XCTAssertNotNil(change14)
        XCTAssertEqual(change14!, -2.8, accuracy: 0.05)

        // Calendar timestamp filtering via Series.between
        let series = Series(samples: steady, trend: Trend.smooth(samples: steady))
        let last7 = series.between(fromMs: baseTime + 24 * dayMs, toMs: baseTime + 30 * dayMs)
        XCTAssertEqual(last7.samples.count, 7)
        XCTAssertEqual(last7.trend.count, 7)
    }

    func testGoalEtaMsLosingGainingAndMovingAway() {
        let now: Int64 = 1_700_000_000_000

        // Losing weight toward a lower goal: 85 -> 80 at -0.5 kg/wk => 10 weeks
        let loseEta = Trend.goalEtaMs(currentTrend: 85.0, goal: 80.0, slopePerWeek: -0.5, nowMs: now)
        XCTAssertEqual(loseEta, now + 10 * 7 * dayMs)

        // Gaining weight toward a higher goal: 65 -> 70 at +0.5 kg/wk => 10 weeks
        let gainEta = Trend.goalEtaMs(currentTrend: 65.0, goal: 70.0, slopePerWeek: +0.5, nowMs: now)
        XCTAssertEqual(gainEta, now + 10 * 7 * dayMs)

        // Moving away from lower goal (going up when goal is down) => nil
        XCTAssertNil(Trend.goalEtaMs(currentTrend: 85.0, goal: 80.0, slopePerWeek: +0.5, nowMs: now))

        // Moving away from higher goal (going down when goal is up) => nil
        XCTAssertNil(Trend.goalEtaMs(currentTrend: 65.0, goal: 70.0, slopePerWeek: -0.5, nowMs: now))

        // Flat / nil / decades away => nil
        XCTAssertNil(Trend.goalEtaMs(currentTrend: 85.0, goal: 80.0, slopePerWeek: 0.0, nowMs: now))
        XCTAssertNil(Trend.goalEtaMs(currentTrend: 85.0, goal: 80.0, slopePerWeek: nil, nowMs: now))
        XCTAssertNil(Trend.goalEtaMs(currentTrend: 85.0, goal: 80.0, slopePerWeek: -0.001, nowMs: now))
    }

    // MARK: - MeasurementCsv

    func testCsvExportAndImportRoundTrip() {
        let tz = TimeZone(identifier: "America/Los_Angeles")!
        func ms(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Int64 {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let date = cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
            return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
        }

        let rows = [
            Measurement(
                timeMs: ms(2026, 10, 1, 7, 30),
                weightKg: 80.25,
                impedanceOhm: 480,
                fatPercent: 21.5,
                leanKg: 62.99,
                waterKg: 45.1,
                bmrKcal: 1730.0,
                source: MeasurementSource.scale,
                note: "after, a run"
            ),
            Measurement(
                timeMs: ms(2026, 10, 2, 7, 45),
                weightKg: 79.9,
                source: MeasurementSource.manual
            ),
        ]

        let csv = MeasurementCsv.export(rows, timeZone: tz)
        XCTAssertTrue(csv.hasPrefix("time,weight_kg,impedance_ohm,body_fat_pct,lean_kg,water_kg,bmr_kcal,source,note\n"))

        let parsed = MeasurementCsv.parse(csv, defaultUnits: .metric, timeZone: tz)
        XCTAssertNil(parsed.problem)
        XCTAssertEqual(parsed.rows.count, 2)
        XCTAssertEqual(parsed.rows[0].timeMs, rows[0].timeMs)
        XCTAssertEqual(parsed.rows[0].weightKg, 80.25, accuracy: 1e-6)
        XCTAssertEqual(parsed.rows[0].impedanceOhm, 480)
        XCTAssertEqual(parsed.rows[0].fatPercent!, 21.5, accuracy: 1e-6)
        XCTAssertEqual(parsed.rows[0].leanKg!, 62.99, accuracy: 1e-3)
        XCTAssertEqual(parsed.rows[0].waterKg!, 45.1, accuracy: 1e-3)
        XCTAssertEqual(parsed.rows[0].bmrKcal!, 1730.0, accuracy: 1.0)
        XCTAssertEqual(parsed.rows[0].note, "after, a run")
        XCTAssertNil(parsed.rows[1].fatPercent)
    }

    func testCsvVendorFormatsBomAndQuoting() {
        let tz = TimeZone(identifier: "America/Los_Angeles")!

        // Foreign pounds export
        let lbCsv = "Date,Weight (lb),Body Fat %\n2026-09-01 07:10,180.4,22.1\n2026-09-02 07:12,179.8,\n"
        let pLb = MeasurementCsv.parse(lbCsv, defaultUnits: .metric, timeZone: tz)
        XCTAssertEqual(pLb.rows.count, 2)
        XCTAssertEqual(pLb.rows[0].weightKg, 180.4 / Units.lbPerKg, accuracy: 1e-6)
        XCTAssertEqual(pLb.rows[0].fatPercent!, 22.1, accuracy: 1e-6)
        XCTAssertNil(pLb.rows[1].fatPercent)

        // Semicolon delimiter + European comma decimal + default units
        let semiCsv = "time;weight\n2026-09-01 07:10;180,4\n"
        let pSemi = MeasurementCsv.parse(semiCsv, defaultUnits: .imperial, timeZone: tz)
        XCTAssertEqual(pSemi.rows.count, 1)
        XCTAssertEqual(pSemi.rows[0].weightKg, 180.4 / Units.lbPerKg, accuracy: 1e-6)

        // UTF-8 BOM & escaped quotes
        let bomCsv = "\u{FEFF}date,weight_kg,note\n2026-09-01 07:10,80,\"said \"\"hi\"\", ok\"\n"
        let pBom = MeasurementCsv.parse(bomCsv, defaultUnits: .metric, timeZone: tz)
        XCTAssertNil(pBom.problem)
        XCTAssertEqual(pBom.rows.count, 1)
        XCTAssertEqual(pBom.rows[0].note, "said \"hi\", ok")

        // Fat-free mass column not confused with body fat
        let ffmCsv = "date,weight_kg,fat_free_mass_kg\n2026-09-01 07:10,80,62\n"
        let pFfm = MeasurementCsv.parse(ffmCsv, defaultUnits: .metric, timeZone: tz)
        XCTAssertNil(pFfm.rows[0].fatPercent)
        XCTAssertEqual(pFfm.rows[0].leanKg!, 62.0, accuracy: 1e-9)

        // Bad rows counted & skipped
        let badCsv = "date,weight_kg\n2026-09-01 07:10,80\nnot a date,80\n2026-09-03 07:10,abc\n2026-09-04 07:10,5000\n"
        let pBad = MeasurementCsv.parse(badCsv, defaultUnits: .metric, timeZone: tz)
        XCTAssertEqual(pBad.rows.count, 1)
        XCTAssertEqual(pBad.skipped, 3)

        // Missing header columns
        let pMissing = MeasurementCsv.parse("foo,bar\n1,2\n", defaultUnits: .metric, timeZone: tz)
        XCTAssertNotNil(pMissing.problem)
        XCTAssertTrue(pMissing.rows.isEmpty)

        // Epoch seconds & milliseconds
        XCTAssertEqual(MeasurementCsv.parseTime("1700000000", timeZone: tz), 1_700_000_000_000)
        XCTAssertEqual(MeasurementCsv.parseTime("1700000000000", timeZone: tz), 1_700_000_000_000)

        // US style dates & date-only rows default to 08:00 local
        let usCsv = "Date,Weight (kg)\n9/1/2026 7:10 AM,80.0\n09/02/2026,79.5\n"
        let pUs = MeasurementCsv.parse(usCsv, defaultUnits: .metric, timeZone: tz)
        XCTAssertEqual(pUs.rows.count, 2)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        XCTAssertEqual(cal.component(.hour, from: pUs.rows[0].date), 7)
        XCTAssertEqual(cal.component(.minute, from: pUs.rows[0].date), 10)
        XCTAssertEqual(cal.component(.hour, from: pUs.rows[1].date), 8)
        XCTAssertEqual(cal.component(.minute, from: pUs.rows[1].date), 0)
    }

    // MARK: - BLE Protocols (All 4)

    func testVitafitProtocolAndAssembler() {
        let stable = VitafitProtocol.parse(VitafitProtocol.fromHex("5a 0a 26 10 02 00 00 21 21 34 0a aa"))
        XCTAssertEqual(stable, .weight(kg: 85.00, stable: true, flag: 2))

        let settling = VitafitProtocol.parse(VitafitProtocol.fromHex("5a 0a 26 10 01 00 00 21 21 43 7e aa"))
        XCTAssertEqual(settling, .weight(kg: 85.15, stable: false, flag: 1))

        let impA = VitafitProtocol.parse(VitafitProtocol.fromHex("5a 0b 26 11 00 00 00 00 00 01 89 b4 aa"))
        let impB = VitafitProtocol.parse(VitafitProtocol.fromHex("5a 0b 26 11 00 00 00 00 00 01 85 b8 aa"))
        XCTAssertEqual(impA, .impedance(ohm: 393))
        XCTAssertEqual(impB, .impedance(ohm: 389))

        // Invalid frames rejected
        XCTAssertNil(VitafitProtocol.parse(VitafitProtocol.fromHex("5a 0a 26 10 02 00 00 21 21 34 ff aa")))
        XCTAssertNil(VitafitProtocol.parse(VitafitProtocol.fromHex("a5 0a 26 10 02 00 00 21 21 34 0a aa")))
        XCTAssertNil(VitafitProtocol.parse([UInt8](repeating: 0, count: 5)))

        // Hello commands match vendor capture
        XCTAssertEqual(VitafitProtocol.hello(.metric)[0], VitafitProtocol.fromHex("a5 05 26 33 00 10 aa"))
        XCTAssertEqual(VitafitProtocol.hello(.metric)[1], VitafitProtocol.fromHex("a5 04 26 44 66 aa"))
        XCTAssertEqual(VitafitProtocol.hello(.metric)[2], VitafitProtocol.fromHex("a5 05 26 17 01 35 aa"))
        XCTAssertEqual(VitafitProtocol.hello(.imperial)[2], VitafitProtocol.fromHex("a5 05 26 17 02 36 aa"))

        // Assembler handles split, glued, noise, and corrupt frames
        let assembler = VitafitProtocol.Assembler()
        let w = VitafitProtocol.fromHex("5a 0a 26 10 02 00 00 21 21 34 0a aa")
        let z = VitafitProtocol.fromHex("5a 0b 26 11 00 00 00 00 00 01 89 b4 aa")
        XCTAssertTrue(assembler.feed(Array(w.prefix(5))).isEmpty)
        let reassembled = assembler.feed(Array(w.dropFirst(5)))
        XCTAssertEqual(reassembled, [w])

        let glued = assembler.feed([0x01, 0x02] + w + z)
        XCTAssertEqual(glued.count, 2)
        XCTAssertEqual(VitafitProtocol.parse(glued[1]), .impedance(ohm: 393))

        let bad = VitafitProtocol.fromHex("5a 0a 26 10 02 00 00 21 21 34 ff aa")
        let recovered = assembler.feed(bad + z)
        XCTAssertEqual(recovered, [z])
    }

    func testRenphoProtocolDecoders() {
        // Live weight frame 0x0D: 75.50 kg (0x1D7E)
        let live: [UInt8] = [0x0D, 10, 0x00, 0x1D, 0x7E, 0, 0, 0, 0, 0]
        XCTAssertEqual(RenphoProtocol.parse(live), [.weight(kg: 75.50, stable: false)])

        // Stabilized weight + impedance 0x0F: 82.35 kg (0x202B), 450 ohm (0x01C2)
        let stable: [UInt8] = [0x0F, 10, 0x01, 0x20, 0x2B, 0x01, 0xC2, 0, 0, 0]
        XCTAssertEqual(RenphoProtocol.parse(stable), [.weight(kg: 82.35, stable: true), .impedance(ohm: 450)])

        // Fitdays-style OEM frame inside Renpho
        let fitdays = VitafitProtocol.fromHex("5a 0a 26 10 02 00 00 21 21 34 0a aa")
        XCTAssertEqual(RenphoProtocol.parse(fitdays), [.weight(kg: 85.00, stable: true)])

        // Passive advertisement
        let adv: [UInt8] = [0, 0, 0x01, 0x1E, 0xA0, 0x01, 0xA4]
        XCTAssertEqual(RenphoProtocol.parseAdvertisement(adv), .complete(kg: 78.40, ohm: 420))

        // Brand detection & driver matching
        XCTAssertEqual(ScaleDrivers.detectBrand(name: "RENPHO", serviceUUIDs: []), "Renpho Smart Scale")
        XCTAssertEqual(ScaleDrivers.detectBrand(name: "QN-Scale", serviceUUIDs: []), "Renpho Smart Scale")

        // Header 0x02 / 0x10 variant
        let altFrame: [UInt8] = [0x02, 0x1E, 0xA0, 0x01, 0x01, 0xC2]
        XCTAssertEqual(RenphoProtocol.parse(altFrame), [.weight(kg: 78.40, stable: true), .impedance(ohm: 450)])

        // Driver match with 16-bit normalized UUIDs
        let matched = ScaleDrivers.findDriver(serviceUUIDs: ["FFE0"], charUUIDs: ["FFE1", "FFE2"])
        XCTAssertEqual(matched?.0.name, "Renpho / Yolanda")
        XCTAssertEqual(matched?.1.writeUUID, RenphoProtocol.writeFFE2)
    }

    func testStandardScaleProtocolDecoders() {
        // Metric SI weight: 80.00 kg = 16000 = 0x3E80
        let siPayload: [UInt8] = [0x00, 0x80, 0x3E]
        XCTAssertEqual(StandardScaleProtocol.parseWeight(siPayload), .weight(kg: 80.00, stable: true))

        // Imperial weight: 176.37 lb = 17637 = 0x44E5
        let impPayload: [UInt8] = [0x01, 0xE5, 0x44]
        if case .weight(let kg, let stable) = StandardScaleProtocol.parseWeight(impPayload) {
            XCTAssertEqual(kg, 176.37 / Units.lbPerKg, accuracy: 1e-3)
            XCTAssertTrue(stable)
        } else {
            XCTFail("Expected imperial weight reading")
        }

        // Body Composition (0x2A9C) with bit 9 impedance = 465.0 ohm (4650 = 0x122A)
        let bcsPayload: [UInt8] = [0x00, 0x02, 0xE1, 0x00, 0x2A, 0x12]
        XCTAssertEqual(StandardScaleProtocol.parseBodyComposition(bcsPayload), .impedance(ohm: 465))

        // Body Composition with timestamp (bit 1, +7 bytes) and user ID (bit 2, +1 byte) before impedance (bit 9)
        let bcsWithExtras: [UInt8] = [
            0x06, 0x02, // bits 1, 2, 9
            0xE1, 0x00, // fat %
            0xEA, 0x07, 0x0A, 0x01, 0x08, 0x00, 0x00, // timestamp (7)
            0x01, // user ID (1)
            0x78, 0x13, // 4984 * 0.1 = 498 ohm
        ]
        XCTAssertEqual(StandardScaleProtocol.parseBodyComposition(bcsWithExtras), .impedance(ohm: 498))

        // Driver matching with WSS + BCS
        let matched = ScaleDrivers.findDriver(serviceUUIDs: ["181D", "181B"], charUUIDs: ["2A9D", "2A9C"])
        XCTAssertEqual(matched?.0.name, "Standard Bluetooth Scale")
        XCTAssertEqual(matched?.1.secondaryNotifyUUID, StandardScaleProtocol.charBodyComposition)

        // Brand detection
        XCTAssertEqual(ScaleDrivers.detectBrand(name: "Beurer BF700", serviceUUIDs: []), "Beurer / Sanitas Scale")
        XCTAssertEqual(
            ScaleDrivers.detectBrand(name: "Scale", serviceUUIDs: [StandardScaleProtocol.serviceWSS]),
            "Bluetooth SIG Scale"
        )
    }

    func testXiaomiScaleProtocolDecoders() {
        // Mi Body Composition Scale 2: unit (kg), status (steady 0x20, impedance 0x02), date and time,
        // 480 ohm (0x01E0), 80.00 kg in steps of 5 g (16000 = 0x3E80)
        let payload: [UInt8] = [
            0x02, 0x22,
            0xEA, 0x07, 0x0A, 0x0E, 0x1E, 0x00, 0x00,
            0xE0, 0x01,
            0x80, 0x3E,
        ]
        XCTAssertEqual(XiaomiScaleProtocol.parse(payload, isScale2: true), .complete(kg: 80.00, ohm: 480))

        // Advertisement routing via ScaleDrivers
        let advReading = ScaleDrivers.parseAdvertisement(serviceData: ["181B": payload])
        XCTAssertEqual(advReading, .complete(kg: 80.00, ohm: 480))

        // Unstable live reading
        var live = payload
        live[1] = 0x00
        XCTAssertEqual(XiaomiScaleProtocol.parse(live, isScale2: true), .weight(kg: 80.00, stable: false))

        // Steady, but still measuring the impedance: the reading is not finished yet
        var steady = payload
        steady[1] = 0x20
        XCTAssertEqual(XiaomiScaleProtocol.parse(steady, isScale2: true), .weight(kg: 80.00, stable: true))

        // The person has stepped off, and the scale repeats the last reading
        var gone = payload
        gone[1] = 0xA2
        XCTAssertNil(XiaomiScaleProtocol.parse(gone, isScale2: true))

        // Set to pounds: 176.37 lb (17637 = 0x44E5)
        var pounds = payload
        pounds[0] = 0x03
        pounds[11] = 0xE5
        pounds[12] = 0x44
        guard case .complete(let kg, _)? = XiaomiScaleProtocol.parse(pounds, isScale2: true) else { return XCTFail("No reading in pounds") }
        XCTAssertEqual(kg, 80.0, accuracy: 0.01)

        // Mi Smart Scale: status, weight, date and time. It knows no impedance, so a steady weight is all there is.
        let first: [UInt8] = [0x22, 0x80, 0x3E, 0xEA, 0x07, 0x0A, 0x0E, 0x1E, 0x00, 0x00]
        XCTAssertEqual(ScaleDrivers.parseAdvertisement(serviceData: ["181D": first]), .complete(kg: 80.00, ohm: nil))
        XCTAssertTrue(XiaomiScaleProtocol.isBroadcast(["181D": first]))
        XCTAssertFalse(XiaomiScaleProtocol.isBroadcast(["181D": Array(first.prefix(3))]))

        XCTAssertEqual(ScaleDrivers.detectBrand(name: "MI SCALE2", serviceUUIDs: []), "Xiaomi Mi Scale")
    }

    // MARK: - WeighInMachine

    func testWeighInMachineStabilizationAndTimeout() {
        let machine = WeighInMachine(units: .imperial)
        let hello = machine.onConnected()
        XCTAssertEqual(hello.count, 3)
        XCTAssertEqual(hello[2], .send(VitafitProtocol.hello(.imperial)[2]))

        // Unstable live reading
        let live = machine.onFrame(.weight(kg: 80.2, stable: false, flag: 1), nowMs: 0)
        XCTAssertEqual(live, [.live(kg: 80.2, stable: false)])

        // Stable weight latches and sends ack + transitions to measuring
        let settled = machine.onFrame(.weight(kg: 72.4, stable: true, flag: 2), nowMs: 1_000)
        XCTAssertEqual(settled, [
            .live(kg: 72.4, stable: true),
            .send(VitafitProtocol.ackWeight()),
            .measuring(kg: 72.4),
        ])

        // Duplicate stable frame ignored
        XCTAssertTrue(machine.onFrame(.weight(kg: 72.4, stable: true, flag: 2), nowMs: 1_200).isEmpty)

        // Impedance finishes weigh-in
        let end = machine.onFrame(.impedance(ohm: 468), nowMs: 2_500)
        XCTAssertEqual(end, [
            .send(VitafitProtocol.ackImpedance()),
            .done(WeighInResult(kg: 72.4, impedanceOhm: 468)),
        ])
        XCTAssertTrue(machine.isDone)

        // Nothing happens after done
        XCTAssertTrue(machine.onFrame(.weight(kg: 60.0, stable: true, flag: 2), nowMs: 3_000).isEmpty)

        // Timeout without impedance finishes with weight only
        let timeoutMachine = WeighInMachine(impedanceWaitMs: 6_000)
        _ = timeoutMachine.onFrame(.weight(kg: 72.4, stable: true, flag: 2), nowMs: 1_000)
        XCTAssertTrue(timeoutMachine.onTick(nowMs: 5_000).isEmpty)
        XCTAssertEqual(timeoutMachine.onTick(nowMs: 7_100), [.done(WeighInResult(kg: 72.4, impedanceOhm: nil))])
        XCTAssertTrue(timeoutMachine.isDone)

        // Out-of-range weights ignored
        let boundsMachine = WeighInMachine()
        XCTAssertTrue(boundsMachine.onFrame(.weight(kg: 0.5, stable: true, flag: 2), nowMs: 0).isEmpty)
        XCTAssertTrue(boundsMachine.onFrame(.weight(kg: 500.0, stable: true, flag: 2), nowMs: 0).isEmpty)
        XCTAssertFalse(boundsMachine.isDone)

        // Zero impedance treated as nil
        let zeroImpMachine = WeighInMachine()
        _ = zeroImpMachine.onFrame(.weight(kg: 72.4, stable: true, flag: 2), nowMs: 0)
        let zeroDone = zeroImpMachine.onFrame(.impedance(ohm: 0), nowMs: 100)
        XCTAssertTrue(zeroDone.contains(.done(WeighInResult(kg: 72.4, impedanceOhm: nil))))

        // Broadcast complete reading finishes immediately
        let broadcastMachine = WeighInMachine()
        let doneEffects = broadcastMachine.onReading(.complete(kg: 78.4, ohm: 480), nowMs: 0, driver: XiaomiScaleDriver.shared)
        XCTAssertEqual(doneEffects, [.live(kg: 78.4, stable: true), .done(WeighInResult(kg: 78.4, impedanceOhm: 480))])
        XCTAssertTrue(broadcastMachine.isDone)
    }

    // MARK: - Repository

    func testRepositoryCrudImportAndRecalculate() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repo = WeighInRepository(baseDirectory: tempDir)
        XCTAssertTrue(repo.measurements.isEmpty)

        let saved = repo.saveFromScale(WeighInResult(kg: 80.0, impedanceOhm: 500), timeMs: 1_700_000_000_000)
        XCTAssertEqual(repo.measurements.count, 1)
        XCTAssertNotNil(saved.fatPercent)
        XCTAssertNotNil(saved.bmrKcal)

        // Edit measurement
        let edited = repo.updateMeasurement(
            id: saved.id,
            timeMs: saved.timeMs,
            weightKg: 79.5,
            impedanceOhm: 500,
            fatPercent: saved.fatPercent,
            note: "morning"
        )
        XCTAssertEqual(edited?.weightKg, 79.5)
        XCTAssertEqual(edited?.note, "morning")

        // Delete & restore (Undo)
        repo.deleteMeasurement(id: saved.id)
        XCTAssertTrue(repo.measurements.isEmpty)
        repo.restoreMeasurement(edited!)
        XCTAssertEqual(repo.measurements.count, 1)

        // Import deduplicates same timestamp + weight
        let dupCount = repo.importMeasurements([edited!, Measurement(timeMs: 1_700_086_400_000, weightKg: 79.2)])
        XCTAssertEqual(dupCount, 1)
        XCTAssertEqual(repo.measurements.count, 2)

        // Recalculate after height change
        repo.updateSettings { $0.heightCm = 185.0 }
        let recalc = repo.recalculateAll()
        XCTAssertEqual(recalc, 1)

        // Reload persistence check
        let reloaded = WeighInRepository(baseDirectory: tempDir)
        XCTAssertEqual(reloaded.measurements.count, 2)
        XCTAssertEqual(reloaded.settings.heightCm, 185.0)
    }
}
