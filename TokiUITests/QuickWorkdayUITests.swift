import XCTest

/// Tap a day, tap "Arbeitstag": the day shows the default times of today's weekday.
final class QuickWorkdayUITests: XCTestCase {
    func testOneTapWorkday() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = app.buttons["day-\(formatter.string(from: Date()))"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()

        let quick = app.buttons["quickWorkday"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()

        XCTAssertTrue(app.staticTexts[todaysDefault.times].waitForExistence(timeout: 5))
        XCTAssertFalse(quick.exists)
    }

    func testAdjustBreakBeforeBooking() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        app.buttons["day-\(formatter.string(from: Date()))"].tap()

        app.buttons["quickBreak"].tap()
        app.buttons["0h 30m"].tap()
        let quick = app.buttons["quickWorkday"]
        XCTAssertTrue(quick.label.contains(todaysDefault.withHalfHourBreak), quick.label)
        snapshot(app, "quick-workday")
        quick.tap()

        XCTAssertTrue(app.staticTexts["Pause 0h 30m"].waitForExistence(timeout: 5))
    }

    /// Documentation mode: the swipe books the schedule's times as a proposal that waits for "Passt so".
    func testSwipeOnDocumentedDayIsUnconfirmedProposal() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1"]
        app.launch()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = app.buttons["day-\(formatter.string(from: Date()))"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.swipeRight()
        let swipeButton = app.buttons["Arbeit"]
        if swipeButton.waitForExistence(timeout: 2) { swipeButton.tap() }
        XCTAssertTrue(app.staticTexts[todaysDefault.times].waitForExistence(timeout: 5))

        today.tap()
        // The first tap may only close the swipe actions.
        if !app.staticTexts["dayLegalWork"].waitForExistence(timeout: 2) { today.tap() }
        XCTAssertTrue(app.staticTexts["dayLegalWork"].waitForExistence(timeout: 5))
        let confirm = app.buttons["confirmEntry"]
        reveal(confirm, in: app)
        XCTAssertTrue(confirm.exists, "the proposal is not confirmed yet")
        confirm.tap()
        XCTAssertFalse(confirm.waitForExistence(timeout: 1))
        app.buttons["Sichern"].tap()

        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        XCTAssertTrue(app.staticTexts["dayLegalWork"].waitForExistence(timeout: 5))
        let block = app.buttons["addBlock"]
        reveal(block, in: app)
        XCTAssertFalse(app.buttons["confirmEntry"].exists, "confirmed on save")
    }

    /// The Form is lazy: scroll until the element is on screen.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 6 {
            app.swipeUp()
            tries += 1
        }
    }

    /// Standard schedule: Friday 08:00–13:00 (5 h), every other day 08:30–16:30 (8 h).
    private var todaysDefault: (times: String, withHalfHourBreak: String) {
        Calendar.current.component(.weekday, from: Date()) == 6 ? ("08:00–13:00", "4h 30m") : ("08:30–16:30", "7h 30m")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
}
