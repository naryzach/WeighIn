import XCTest
@testable import WeighInKit

/// What has to hold when something goes wrong, and rules that once were broken.
final class StabilityTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("weigh_in.json") }
    private let t0: Int64 = 1_700_000_000_000

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("StabilityTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func repository() -> WeighInRepository { WeighInRepository(baseDirectory: folder) }

    // MARK: - The file

    func testDamagedFileIsKeptAndTheCopyIsUsed() throws {
        repository().saveFromScale(WeighInResult(kg: 80, impedanceOhm: 500), timeMs: t0)
        // A good start makes the copy.
        XCTAssertNil(repository().problem)
        try Data("{\"measurements\": [{\"ti".utf8).write(to: file)

        let restored = repository()
        XCTAssertEqual(restored.measurements.map(\.weightKg), [80])
        guard case .restoredFromCopy(let damaged)? = restored.problem else { return XCTFail("No notice: \(String(describing: restored.problem))") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(damaged).path))
    }

    func testReadingsThatCanNotBeReadAreLeftOutAndTheRestStays() throws {
        let json = """
        {"settings": {"profileSet": true, "unitSystem": "stones", "ageYears": 41, "themeMode": 7},
         "measurements": [
            {"timeMs": 1700000000000, "weightKg": 80.5, "source": "scale"},
            {"timeMs": "yesterday", "weightKg": 81},
            null,
            {"timeMs": 1700086400000, "weightKg": 80.1, "fatPercent": "much"}
         ]}
        """
        try Data(json.utf8).write(to: file)
        let repo = repository()
        XCTAssertNil(repo.problem)
        XCTAssertEqual(repo.measurements.map(\.weightKg), [80.5, 80.1])
        XCTAssertNil(repo.measurements[1].fatPercent)
        XCTAssertTrue(repo.settings.profileSet)
        XCTAssertEqual(repo.settings.ageYears, 41)
        XCTAssertEqual(repo.settings.themeMode, .system)
    }

    func testChangesThatWaitAreWrittenByFlush() {
        let repo = WeighInRepository(baseDirectory: folder, saveDelay: 60)
        repo.updateSettings { $0.name = "Alex" }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        repo.flush()
        XCTAssertEqual(repository().settings.name, "Alex")
    }

    // MARK: - Apple Health

    func testWhatHealthHasIsDeletedThereToo() {
        let repo = repository()
        let sent = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: nil), timeMs: t0)
        let notSent = repo.saveFromScale(WeighInResult(kg: 81, impedanceOhm: nil), timeMs: t0 + 1000)
        repo.markSynced(idsAndRevs: [(sent.id, sent.rev)])
        repo.deleteMeasurement(id: sent.id)
        repo.deleteMeasurement(id: notSent.id)
        XCTAssertEqual(repo.healthDeletions, [sent.id])
        XCTAssertEqual(repository().healthDeletions, [sent.id])
    }

    func testUndoBeforeAndAfterHealthHasDeleted() {
        let repo = repository()
        let id = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: nil), timeMs: t0).id
        repo.markSynced(idsAndRevs: [(id, 1)])
        let reading = repo.measurements[0]

        repo.deleteMeasurement(id: id)
        repo.restoreMeasurement(reading)
        XCTAssertTrue(repo.healthDeletions.isEmpty)
        XCTAssertEqual(repo.measurements, [reading])

        repo.deleteMeasurement(id: id)
        repo.markDeletionsSynced([id])
        repo.restoreMeasurement(reading)
        XCTAssertNotEqual(repo.measurements[0].rev, repo.measurements[0].healthSyncedRev, "It has to be sent again")
        XCTAssertGreaterThan(repo.measurements[0].rev, reading.rev, "Health ignores a version it had")
    }

    func testAChangeWhileSendingIsSentAgain() {
        let repo = repository()
        let m = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: nil), timeMs: t0)
        repo.updateMeasurement(id: m.id, timeMs: t0, weightKg: 79, impedanceOhm: nil, fatPercent: nil, note: nil)
        repo.markSynced(idsAndRevs: [(m.id, m.rev)])
        XCTAssertNotEqual(repo.measurements[0].rev, repo.measurements[0].healthSyncedRev)
    }

    // MARK: - Editing

    func testTypedBodyFatIsKept() {
        let repo = repository()
        let m = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: 500), timeMs: t0)
        let edited = repo.updateMeasurement(id: m.id, timeMs: t0, weightKg: 81, impedanceOhm: 500, fatPercent: 19, note: nil)
        XCTAssertEqual(edited?.fatPercent, 19)
        XCTAssertEqual(edited?.leanKg ?? 0, 81 * 0.81, accuracy: 0.001)
    }

    func testANewWeightEstimatesTheRestAgain() {
        let repo = repository()
        let m = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: 500), timeMs: t0)
        let edited = repo.updateMeasurement(id: m.id, timeMs: t0, weightKg: 85, impedanceOhm: 500, fatPercent: m.fatPercent, note: nil)
        XCTAssertGreaterThan(edited?.fatPercent ?? 0, m.fatPercent ?? 100)
    }

    func testANoteChangesNothingElse() {
        let repo = repository()
        let m = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: 500), timeMs: t0)
        repo.updateSettings { $0.heightCm = 190 }
        let edited = repo.updateMeasurement(id: m.id, timeMs: t0, weightKg: 80, impedanceOhm: 500, fatPercent: m.fatPercent, note: " after a run ")
        XCTAssertEqual(edited?.fatPercent, m.fatPercent)
        XCTAssertEqual(edited?.waterKg, m.waterKg)
        XCTAssertEqual(edited?.note, "after a run")
        // Saving without a change is no change.
        let same = repo.updateMeasurement(id: m.id, timeMs: t0, weightKg: 80, impedanceOhm: 500, fatPercent: m.fatPercent, note: "after a run")
        XCTAssertEqual(same?.rev, edited?.rev)
    }

    func testAnEditedTimeKeepsTheOrder() {
        let repo = repository()
        let first = repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: nil), timeMs: t0)
        repo.saveFromScale(WeighInResult(kg: 81, impedanceOhm: nil), timeMs: t0 + 10_000)
        repo.updateMeasurement(id: first.id, timeMs: t0 + 20_000, weightKg: 80, impedanceOhm: nil, fatPercent: nil, note: nil)
        XCTAssertEqual(repo.measurements.map(\.weightKg), [81, 80])
    }

    func testRecalculatingCountsOnlyWhatChanges() {
        let repo = repository()
        repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: 500), timeMs: t0)
        repo.saveFromScale(WeighInResult(kg: 80, impedanceOhm: nil), timeMs: t0 + 1000)
        XCTAssertEqual(repo.recalculateAll(), 0)
        repo.updateSettings { $0.ageYears = 60; $0.heightCm = 168 }
        XCTAssertEqual(repo.recalculateAll(), 1)
        XCTAssertEqual(repo.recalculateAll(), 0)
    }

    // MARK: - CSV

    func testImportingTheOwnExportAddsNothing() {
        let repo = repository()
        // The app stores milliseconds, and the file has none.
        repo.saveFromScale(WeighInResult(kg: 80.123, impedanceOhm: 500), timeMs: t0 + 567)
        repo.saveFromScale(WeighInResult(kg: 79.9, impedanceOhm: nil), timeMs: t0 + 90_000_321)
        let parsed = MeasurementCsv.parse(MeasurementCsv.export(repo.measurements), defaultUnits: .metric)
        XCTAssertEqual(parsed.rows.count, 2)
        XCTAssertEqual(repo.importMeasurements(parsed.rows), 0)
    }

    func testNotesWithLineBreaksAndQuotes() {
        let note = "said \"hi\",\nthen left"
        let row = Measurement(timeMs: t0, weightKg: 80, note: note)
        let parsed = MeasurementCsv.parse(MeasurementCsv.export([row]), defaultUnits: .metric)
        XCTAssertEqual(parsed.rows.map(\.note), [note])
        XCTAssertEqual(parsed.skipped, 0)

        // One inch mark is no opening quote.
        let inch = "date,weight_kg,note\n2026-09-01 07:10,80,waist 34\" today\n2026-09-02 07:10,79,\n"
        XCTAssertEqual(MeasurementCsv.parse(inch, defaultUnits: .metric).rows.count, 2)
    }

    func testStrangeNumbersAndDatesDoNotCrash() {
        let csv = """
        date,weight_kg,impedance_ohm
        2026-09-01 07:10,80,99999999999999999999999999
        01/02/03,80,500
        2026-09-03 07:10,80,-5
        """
        let parsed = MeasurementCsv.parse(csv, defaultUnits: .metric)
        XCTAssertEqual(parsed.rows.count, 2)
        XCTAssertEqual(parsed.skipped, 1, "The year 3 is no date")
        XCTAssertEqual(parsed.rows.map(\.impedanceOhm), [nil, nil])
        XCTAssertNotNil(MeasurementCsv.parse("", defaultUnits: .metric).problem)
    }

    func testTheRightColumnsAreFound() {
        let csv = "Date,Target Weight (kg),Weight (kg),Visceral fat,Fat mass (kg),Body fat (%)\n2026-09-01 07:10,70,80,9,17,21.5\n"
        let row = MeasurementCsv.parse(csv, defaultUnits: .metric).rows.first
        XCTAssertEqual(row?.weightKg, 80)
        XCTAssertEqual(row?.fatPercent, 21.5)
    }

    func testALongFileIsReadQuickly() {
        var csv = "Date,Weight (kg)\n"
        for i in 0..<5000 { csv += "\(1 + i % 12)/\(1 + i % 28)/\(2010 + i % 15) \(1 + i % 12):0\(i % 10) PM,80.\(i % 10)\n" }
        let start = Date()
        XCTAssertEqual(MeasurementCsv.parse(csv, defaultUnits: .metric).rows.count, 5000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    // MARK: - Scales

    func testABodyCompositionMessageIsNoWeight() {
        // Flags 0x0200, fat 22.5 %, impedance 465 ohm. Read as a weight this would be 288 kg.
        let bytes: [UInt8] = [0x00, 0x02, 0xE1, 0x00, 0x2A, 0x12]
        let driver = StandardWssScaleDriver.shared
        XCTAssertEqual(driver.parseData(bytes, from: StandardScaleProtocol.charBodyComposition, units: .metric), [.impedance(ohm: 465)])
        XCTAssertEqual(driver.parseData([0x00, 0x80, 0x3E], from: StandardScaleProtocol.charWeightMeasurement, units: .metric), [.weight(kg: 80, stable: true)])
    }

    func testShortMessagesAreIgnored() {
        for length in 0..<13 {
            let bytes = [UInt8](repeating: 0xFF, count: length)
            _ = XiaomiScaleProtocol.parse(bytes, isScale2: true)
            _ = XiaomiScaleProtocol.parse(bytes, isScale2: false)
            _ = RenphoProtocol.parse(bytes)
            _ = RenphoProtocol.parseAdvertisement(bytes)
            _ = StandardScaleProtocol.parse(bytes)
            _ = VitafitProtocol.parse(bytes)
        }
        XCTAssertNil(ScaleDrivers.parseAdvertisement(serviceData: ["181B": [0x02, 0x22, 0x80]]))
    }

    // MARK: - Numbers and dates

    func testNumbersInFields() {
        XCTAssertEqual(WeighInFormatters.plain(80, decimals: 1), "80")
        XCTAssertEqual(WeighInFormatters.plain(178.4, decimals: 1), "178.4")
        XCTAssertEqual(WeighInFormatters.plain(100, decimals: 0), "100")
        XCTAssertEqual(WeighInFormatters.parseDecimal(" 80,5 "), 80.5)
        XCTAssertNil(WeighInFormatters.parseDecimal("inf"))
        XCTAssertNil(WeighInFormatters.parseDecimal(""))
    }

    func testAxisLabelsFitTheirLines() {
        XCTAssertEqual(WeighInFormatters.axisDecimals(step: 5), 0)
        XCTAssertEqual(WeighInFormatters.axisDecimals(step: 0.5), 1)
        XCTAssertEqual(WeighInFormatters.axisDecimals(step: 0.25), 2)
    }

    func testDaysAreCountedByTheCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func ms(_ day: Int, _ hour: Int) -> Int64 {
            Int64(calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!.timeIntervalSince1970 * 1000)
        }
        // Eleven hours, but over midnight.
        XCTAssertEqual(WeighInFormatters.relativeTime(ms(10, 20), nowMs: ms(11, 7), calendar: calendar), "yesterday")
        XCTAssertEqual(WeighInFormatters.relativeTime(ms(11, 1), nowMs: ms(11, 7), calendar: calendar), "6 h ago")
        XCTAssertEqual(WeighInFormatters.relativeTime(ms(8, 23), nowMs: ms(11, 7), calendar: calendar), "3 days ago")
        XCTAssertEqual(WeighInFormatters.relativeTime(ms(11, 8), nowMs: ms(11, 7), calendar: calendar), "just now")
    }

    // MARK: - Trend

    func testSmoothingALongHistoryIsQuickAndTheSame() {
        let day: Int64 = 86_400_000
        let samples = (0..<4000).map { Sample(timeMs: Int64($0) * day, value: 80 + sin(Double($0) / 9)) }
        let start = Date()
        let trend = Trend.smooth(samples: samples)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(trend.count, samples.count)
        // Far apart readings do not touch each other: the piece alone gives the same.
        let piece = Array(samples[1000..<1100])
        XCTAssertEqual(Trend.smooth(samples: piece)[50], trend[1050], accuracy: 1e-9)
    }

    func testAMetricNeedsTwoReadings() {
        let one = Analysis(rows: [Measurement(timeMs: t0, weightKg: 80, fatPercent: 20), Measurement(timeMs: t0 + 1, weightKg: 80)])
        XCTAssertFalse(one.hasTrend(metric: .bodyFat, heightCm: 180))
        XCTAssertTrue(one.hasTrend(metric: .bmi, heightCm: 180))
        XCTAssertFalse(one.hasTrend(metric: .bmi, heightCm: 0))
        XCTAssertEqual(Metric.bmi.formatDelta(value: -0.01, system: .metric), "0.0")
    }
}
