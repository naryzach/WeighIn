import XCTest

/// Goes through the app like a person would, and saves a picture of every screen.
/// The tests run in the order of their names on a new simulator, and each one goes on with the data of the one before.
final class ScreensTest: XCTestCase {
    private let app = XCUIApplication()
    private var isReporting = false

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launch()
    }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    /// Leaves the reason and what was on the screen next to the pictures. The build prints it.
    override func record(_ issue: XCTIssue) {
        // SwiftUI says this about its own bar above the keyboard, which has no size yet when it comes up.
        // It is left out before the app is asked for anything, because asking can bring up the next message.
        if issue.compactDescription.contains("Invalid frame dimension") { return }
        let folder = ProcessInfo.processInfo.environment["SCREENS"]
        if let folder, isReporting {
            // Something went wrong while the reason was being written down. Without this, nobody would know what.
            let file = URL(fileURLWithPath: folder).appendingPathComponent("problem-\(name.suffix(14).filter(\.isLetter))-\(ProcessInfo.processInfo.processIdentifier).txt")
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? Data("\(name), while reporting: \(issue.compactDescription)\n".utf8).write(to: file)
        }
        if let folder, !isReporting {
            isReporting = true
            defer { isReporting = false }
            let width = Int(min(app.frame.width, app.frame.height))
            let line = issue.sourceCodeContext.location?.lineNumber ?? 0
            let report = "\(name) on \(width), line \(line): \(issue.compactDescription)\n\(app.debugDescription)\n"
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? Data(report.utf8).write(to: URL(fileURLWithPath: folder).appendingPathComponent("problem-\(width)-\(name.suffix(14).filter(\.isLetter))-\(line).txt"))
        }
        super.record(issue)
    }

    // MARK: - Helpers

    private func picture(_ name: String, after seconds: Double = 0.7) {
        Thread.sleep(forTimeInterval: seconds)
        guard let folder = ProcessInfo.processInfo.environment["SCREENS"] else { return }
        let size = app.frame.size
        let file = "\(Int(min(size.width, size.height)))-\(name).jpg"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.7)?
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(file))
    }

    private func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    /// The first button whose name starts like this.
    private func button(startingWith start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func button(containing part: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func tap(_ name: String, scroll: Bool = false, line: UInt = #line) {
        tap(button(name), name, scroll: scroll, line: line)
    }

    /// Scrolls down to the element first, when asked to.
    private func tap(_ element: XCUIElement, _ name: String, scroll: Bool = false, line: UInt = #line) {
        if scroll {
            for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
            // Half under the tab bar it counts as reachable, but the tap would go to the bar.
            if element.exists, element.frame.maxY > app.frame.height - 110 { app.swipeUp(velocity: .slow) }
        }
        guard element.waitForExistence(timeout: 5) else {
            picture("99-missing-\(line)")
            return XCTFail("There is no \(name)", line: line)
        }
        element.tap()
    }

    /// Types into a field, in place of what is there.
    private func type(_ text: String, into label: String, line: UInt = #line) {
        let fields = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d OR elementType == %d)", label,
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue, XCUIElement.ElementType.searchField.rawValue))
        // A form behind the sheet can have a field with the same name.
        _ = fields.firstMatch.waitForExistence(timeout: 5)
        let field = (0..<fields.count).map { fields.element(boundBy: $0) }.last { $0.isHittable } ?? fields.firstMatch
        tap(field, "field \(label)", line: line)
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(text)
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    private func see(_ part: String, within seconds: Double = 5, line: UInt = #line) {
        guard !text(part).waitForExistence(timeout: seconds) else { return }
        picture("99-missing-\(line)")
        XCTFail("\(part) is not on the screen", line: line)
    }

    /// Taps a button of a question. A tap while the question is still coming up can get lost, so it is asked for again.
    private func answer(_ name: String, line: UInt = #line) {
        let choice = app.alerts.buttons[name].firstMatch
        guard choice.waitForExistence(timeout: 5) else { return XCTFail("There is no question with \(name)", line: line) }
        Thread.sleep(forTimeInterval: 0.5)
        choice.tap()
        if !app.alerts.firstMatch.waitForNonExistence(timeout: 2), choice.exists { choice.tap() }
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    /// Taps the switch itself. A tap on the words next to it does nothing.
    private func flip(_ start: String, line: UInt = #line) {
        let row = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        for _ in 0..<12 where !(row.exists && row.isHittable && row.frame.maxY < app.frame.height - 60) { app.swipeUp(velocity: .slow) }
        guard row.exists else { return XCTFail("There is no switch \(start)", line: line) }
        row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -26, dy: 0)).tap()
    }

    private func scrollDown(to part: String) {
        for _ in 0..<12 where !(text(part).exists && text(part).isHittable) { app.swipeUp(velocity: .slow) }
    }

    /// The phone may ask for Bluetooth. The question belongs to the system.
    private func allowBluetooth() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for name in ["Allow", "OK"] where system.alerts.buttons[name].firstMatch.waitForExistence(timeout: 1) {
            system.alerts.buttons[name].firstMatch.tap()
        }
    }

    /// The data file of the app on this simulator.
    private func dataFile() throws -> URL {
        let apps = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("Documents/WeighIn/weigh_in.json") }
        return try XCTUnwrap(files.first { FileManager.default.fileExists(atPath: $0.path) }, "The app has saved nothing")
    }

    /// Fourteen months of readings, so that the charts have something to show.
    private func writeHistory() throws {
        app.terminate()
        let file = try dataFile()
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var rows = data["measurements"] as? [[String: Any]] ?? []
        let now = Date().timeIntervalSince1970
        for day in stride(from: 425, to: 1, by: -1) where day % 5 != 0 && !(180..<200).contains(day) {
            let kg = 74 + Double(day) * 0.02 + sin(Double(day) * 1.7) * 0.6
            let fat = 18 + Double(day) * 0.012 + sin(Double(day) * 0.9) * 0.5
            rows.append([
                "id": UUID().uuidString, "timeMs": Int64((now - Double(day) * 86_400) * 1000), "weightKg": (kg * 10).rounded() / 10,
                "impedanceOhm": 480 + day % 40, "fatPercent": (fat * 10).rounded() / 10, "leanKg": kg * (1 - fat / 100), "waterKg": kg * 0.56,
                "bmrKcal": 1700, "source": "scale", "rev": 1, "healthSyncedRev": 0,
            ])
        }
        data["measurements"] = rows
        try JSONSerialization.data(withJSONObject: data).write(to: file)
        app.launch()
    }

    // MARK: - Tests

    func testA_Welcome() {
        see("Welcome to WeighIn")
        picture("01-welcome", after: 1.5)
        type("Alex", into: "Name (optional)")
        tap("Done")
        app.swipeUp()
        type("9", into: "Height, feet")
        picture("02-height")
        tap("Done")
        see("The height has to be between")
        picture("03-wrong-height")
        type("5", into: "Height, feet")
        type("10", into: "Height, inches")
        tap("Done")
        XCTAssertTrue(text("The height has to be between").waitForNonExistence(timeout: 3))
        type("160", into: "Goal weight (optional)")
        tap("Done")
        picture("04-filled-in")
        tap("Continue", scroll: true)
        see("Welcome back, Alex")
        picture("05-today-empty", after: 1)
        tap("Trends")
        see("No weight readings yet")
        picture("06-trends-empty")
        tap("History")
        see("Nothing here yet")
        picture("07-history-empty")
    }

    func testB_Weighing() {
        tap("Set up scale", scroll: true)
        allowBluetooth()
        picture("10-pair", after: 1)
        tap("Diagnostics", scroll: true)
        see("Bluetooth state")
        tap("Clear log")
        see("No Bluetooth events logged yet")
        tap("Simulate")
        see("Saved 159.6 lb")
        picture("11-diagnostics", after: 0.2)
        tap("Clear log")
        back()
        Thread.sleep(forTimeInterval: 1)
        back()
        Thread.sleep(forTimeInterval: 1)
        see("BMI")
        picture("12-first-reading")
        XCTAssertFalse(text("since last").exists)

        tap("Settings")
        tap("Diagnostics and raw Bluetooth log", scroll: true)
        tap("Slowly")
        back()
        Thread.sleep(forTimeInterval: 0.8)
        back()
        picture("13-weighing", after: 1.2)
        picture("14-measuring", after: 5.5)
        see("since last", within: 25)
        picture("15-saved", after: 0.2)
        tap("Undo")
        XCTAssertTrue(text("since last").waitForNonExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
    }

    func testC_ByHand() {
        tap("Add weigh-in")
        XCTAssertTrue(button("Save").waitForExistence(timeout: 5))
        XCTAssertFalse(button("Save").isEnabled)
        picture("20-add", after: 1)
        type("99999", into: "Weight (lb)")
        see("The weight has to be between")
        XCTAssertFalse(button("Save").isEnabled)
        picture("21-too-heavy")
        type("165.2", into: "Weight (lb)")
        type("22,5", into: "Body fat % (optional)")
        tap("Done")
        type("After a run", into: "Note (optional)")
        picture("22-filled-in")
        tap("Save")
        see("since last")
        picture("23-today", after: 1)

        tap("History")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'After a run'")).firstMatch
        tap(row, "the reading")
        XCTAssertTrue(app.navigationBars["Edit weigh-in"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Weight (lb)"].firstMatch.value as? String, "165.2")
        XCTAssertEqual(app.textFields["Body fat % (optional)"].firstMatch.value as? String, "22.5")
        picture("24-edit", after: 1)
        type("164", into: "Weight (lb)")
        tap("Done")
        tap("Save")
        XCTAssertTrue(button(containing: "164.0 lb").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        picture("25-history")

        row.swipeLeft()
        picture("26-swipe")
        if button("Delete").waitForExistence(timeout: 2) { button("Delete").tap() }
        see("Deleted 164.0 lb")
        picture("27-deleted", after: 0.3)
        tap("Undo")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)

        // The first swipe after a start ended the app about every third time, so it is tried more than once.
        for _ in 0..<5 {
            app.terminate()
            app.launch()
            tap("History")
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1.5)
            row.swipeLeft()
            Thread.sleep(forTimeInterval: 0.7)
            if button("Delete").waitForExistence(timeout: 2) { button("Delete").tap() }
            see("Deleted 164.0 lb")
            tap("Undo")
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
        }
    }

    func testD_Trends() throws {
        try writeHistory()
        see("since last")
        picture("30-today-full", after: 1)
        app.swipeUp()
        picture("31-today-goal")
        app.swipeDown()
        tap(button(startingWith: "Last 30 days"), "the small chart", scroll: true)
        see("Tap or drag the chart")
        picture("32-trends-month")
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Chart of'")).firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        picture("33-one-reading")
        app.swipeUp()
        picture("34-trends-end")
        app.swipeDown()

        tap(button(startingWith: "Range"), "the range")
        tap("All Time")
        picture("35-all-time", after: 1)
        tap(button(startingWith: "Metric"), "the metric")
        picture("36-metrics", after: 1)
        tap("Body fat")
        picture("37-body-fat", after: 1)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        picture("38-last-reading")
        tap(button(startingWith: "Range"), "the range")
        tap("1 Week")
        picture("39-week", after: 1)
        XCUIDevice.shared.orientation = .landscapeLeft
        picture("40-trends-landscape", after: 1.5)
        tap("Today")
        picture("41-today-landscape", after: 1)
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1)
        tap("History")
        picture("42-history-long", after: 1)
        app.swipeUp()
        picture("43-history-further")
    }

    func testE_Settings() {
        tap("Settings")
        picture("50-settings", after: 1)
        tap("kg, cm")
        app.swipeUp(velocity: .slow)
        let height = app.textFields["Height (cm)"].firstMatch
        XCTAssertTrue(height.waitForExistence(timeout: 5))
        XCTAssertEqual(height.value as? String, "177.8")
        picture("51-metric")
        scrollDown(to: "WeighIn only writes to Apple Health")
        picture("52-health")
        scrollDown(to: "What this app stores")
        picture("53-data")
        tap("Export CSV")
        picture("54-export", after: 3)
        if button("Close").waitForExistence(timeout: 3) { button("Close").tap() } else { app.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1.5)
        tap("Recalculate body composition")
        see("Recalculated")
        picture("55-recalculated", after: 0.3)
        tap("What this app stores and shares", scroll: true)
        picture("56-privacy", after: 1)
        back()
        Thread.sleep(forTimeInterval: 1)
        tap("Dark", scroll: true)
        picture("57-dark", after: 1)
        tap("System")
        app.terminate()
        app.launch()
        // Looking at the settings must not have changed the height.
        tap("Settings")
        app.swipeUp(velocity: .slow)
        XCTAssertEqual(height.value as? String, "177.8")
        app.swipeDown(velocity: .fast)
        tap("lb, ft")
    }

    func testF_Health() {
        tap("Settings")
        flip("Share weigh-ins")
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Turn On All'")).firstMatch
        if all.waitForExistence(timeout: 10) {
            picture("60-health-question", after: 1)
            all.tap()
            Thread.sleep(forTimeInterval: 0.7)
            app.buttons["Allow"].firstMatch.tap()
        }
        see("Sent")
        picture("61-health-on", after: 0.3)
        XCTAssertTrue(button("Send all again").waitForExistence(timeout: 5))
        see("Up to date")
    }

    func testG_LargeLetters() {
        app.terminate()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        picture("70-today-large", after: 1.5)
        app.swipeUp()
        picture("71-today-large-2")
        tap("Trends")
        picture("72-trends-large", after: 1)
        tap("History")
        picture("73-history-large", after: 1)
    }

    func testH_DeletingEverything() {
        tap("Settings")
        tap("Delete all readings", scroll: true)
        picture("90-delete-question", after: 1)
        answer("Cancel")
        Thread.sleep(forTimeInterval: 0.7)
        tap("Delete all readings")
        answer("Delete")
        see("All readings deleted")
        back()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(text("since last").exists)
        picture("91-all-gone")
        app.terminate()
        app.launch()
        tap("History")
        see("Nothing here yet")
    }

    /// Runs on its own, after the build has switched the simulators to dark mode.
    func testZ_Dark() throws {
        try writeHistory()
        picture("80-today-dark", after: 1.5)
        app.swipeUp()
        picture("81-today-dark-2")
        tap("Trends")
        picture("82-trends-dark", after: 1)
        tap("History")
        picture("83-history-dark", after: 1)
        tap(button(containing: " lb"), "the first reading")
        picture("84-edit-dark", after: 1)
        tap("Cancel")
        Thread.sleep(forTimeInterval: 1)
    }
}
