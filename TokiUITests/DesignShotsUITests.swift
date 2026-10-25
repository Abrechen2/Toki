import XCTest

/// Screenshots of the documentation mode's screens with the synthetic design demo, to compare
/// them with the design canvas. Runs only with SCREENSHOT_DIR and DESIGN_SHOTS=1 set
/// (TEST_RUNNER_ prefix for xcodebuild).
final class DesignShotsUITests: XCTestCase {
    private var dir: URL!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"]
        try XCTSkipUnless(path != nil && ProcessInfo.processInfo.environment["DESIGN_SHOTS"] == "1")
        dir = URL(fileURLWithPath: path!)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_DESIGN_DEMO": "1", "TOKI_EXPORT_DIR": dir.path]
        app.launch()
    }

    func testMain() {
        let stamp = app.buttons["stampIn"]
        if stamp.waitForExistence(timeout: 5) { stamp.tap() }
        shot("2-main")
        app.buttons["Vorheriger Monat"].tap()
        // The list keeps its offset when the month changes: scroll to the first days of the month.
        let first = app.buttons["day-\(Self.iso(Self.lastMonthStart))"]
        for _ in 0..<10 where !(first.exists && first.isHittable) { app.swipeDown(velocity: .fast) }
        shot("2-month-rows")
    }

    func testDays() {
        app.buttons["Vorheriger Monat"].tap()
        open(offset: 7)
        shot("3-day-violation")
        app.swipeUp()
        shot("3-day-violation-2")
        app.buttons["Abbrechen"].tap()
        open(offset: 14)
        shot("4a-day-ask")
        app.swipeUp()
        shot("4a-day-ask-2")
        app.buttons["Abbrechen"].tap()
        open(offset: 9)
        shot("4b-day-travel")
        app.swipeUp()
        shot("4b-day-travel-2")
        app.swipeUp()
        shot("4b-day-travel-3")
    }

    func testRestDay() {
        let tomorrow = Self.nextWeekday()
        if Calendar.current.component(.month, from: tomorrow) != Calendar.current.component(.month, from: Date()) {
            app.buttons["Nächster Monat"].tap()
        }
        open(app.buttons["day-\(Self.iso(tomorrow))"])
        guard app.chooseDayType("replacementRest") else { return XCTFail("rest day type") }
        sleep(1)
        shot("5-rest-day")
        app.swipeUp()
        shot("5-rest-day-2")
    }

    /// Wave 4: quick entry of an empty day (8a), after a preset (8b), the month selection (8c) and
    /// the presets page (8d).
    func testQuickEntry() {
        let tomorrow = Self.nextWeekday()
        if Calendar.current.component(.month, from: tomorrow) != Calendar.current.component(.month, from: Date()) {
            app.buttons["Nächster Monat"].tap()
        }
        open(app.buttons["day-\(Self.iso(tomorrow))"])
        shot("8a-quick-day")
        app.buttons["preset-office"].tap()
        shot("8b-quick-done")
        app.swipeUp()
        shot("8b-quick-done-2")
        app.buttons["Abbrechen"].tap()
        let discard = app.alerts.buttons["Verwerfen"]
        if discard.waitForExistence(timeout: 3) { discard.tap() }
        // Only past empty days can be selected: last month has the missing day.
        app.buttons["Vorheriger Monat"].tap()
        app.buttons["Hinzufügen"].tap()
        app.buttons["startSelection"].tap()
        sleep(1)
        app.buttons["selectAllEmpty"].tap()
        shot("8c-quick-month")
        app.buttons["endSelection"].tap()
        app.tabBars.buttons["Mehr"].tap()
        let presets = app.buttons["presets"]
        XCTAssertTrue(presets.waitForExistence(timeout: 5))
        presets.tap()
        shot("8d-presets")
    }

    func testMonthClose() {
        app.tabBars.buttons["Export"].tap()
        let row = app.buttons["close-\(Self.monthKey(Self.lastMonthStart))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["createStatement"].waitForExistence(timeout: 5))
        shot("6-close-before")
        let create = app.buttons["createStatement"]
        if reveal(create) { create.tap() }
        sleep(2)
        app.swipeDown()
        app.swipeDown()
        shot("6-close")
        app.swipeUp()
        shot("6-close-2")
    }

    func testSettings() {
        app.tabBars.buttons["Mehr"].tap()
        let job = app.buttons["Testjob"].firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 5))
        job.tap()
        let toggle = app.switches["complianceToggle"]
        _ = reveal(toggle)
        shot("1-settings")
        app.swipeUp()
        shot("1-settings-2")
        let rules = app.buttons["complianceRules"]
        if reveal(rules) {
            rules.tap()
            sleep(1)
            shot("1b-rules")
            for index in 2...5 {
                app.swipeUp()
                shot("1b-rules-\(index)")
            }
        }
    }

    // MARK: Steps

    private func shot(_ name: String) {
        sleep(1)
        try? app.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
    }

    /// Opens the day `offset` days after the first Monday of last month.
    private func open(offset: Int) {
        let date = Calendar.current.date(byAdding: .day, value: offset, to: Self.firstMonday)!
        open(app.buttons["day-\(Self.iso(date))"])
    }

    private func open(_ row: XCUIElement) {
        var tries = 0
        func placed() -> Bool { row.exists && row.isHittable && (330...620).contains(row.frame.midY) }
        while !placed() && tries < 30 {
            if row.exists {
                // Short drags towards the middle; a swipe would overshoot.
                drag(by: row.frame.midY < 330 ? 160 : -160)
            } else if tries < 12 {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
            tries += 1
        }
        XCTAssertTrue(placed(), "row \(row.identifier) on screen")
        // A tap while the list still glides can get lost: try once more.
        for _ in 0..<2 where !app.buttons["Sichern"].exists {
            sleep(1)
            row.tap()
            _ = app.buttons["Sichern"].waitForExistence(timeout: 4)
        }
        XCTAssertTrue(app.buttons["Sichern"].exists, "editor of \(row.identifier)")
        sleep(1)
    }

    /// Drags the list by `points` (positive moves the content down).
    private func drag(by points: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: points)))
        sleep(1)
    }

    private func reveal(_ element: XCUIElement) -> Bool {
        if element.waitForExistence(timeout: 3) && element.isHittable { return true }
        for index in 0..<12 {
            if index < 6 { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
            if element.exists && element.isHittable { return true }
        }
        return false
    }

    // MARK: Dates (as DesignDemo places them)

    private static var lastMonthStart: Date {
        let calendar = Calendar.current
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        return calendar.date(byAdding: .month, value: -1, to: thisMonth)!
    }

    private static var firstMonday: Date {
        var day = lastMonthStart
        while Calendar.current.component(.weekday, from: day) != 2 {
            day = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        }
        return day
    }

    private static func nextWeekday() -> Date {
        var day = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        while !(2...6).contains(Calendar.current.component(.weekday, from: day)) {
            day = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        }
        return day
    }

    private static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func monthKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: date)
    }
}
