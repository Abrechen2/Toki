import XCTest

/// Quick entry of an empty day: preset buttons, typed times and the other day types, the same
/// with and without the documentation mode (wave 4, artboard 8a).
final class QuickWorkdayUITests: XCTestCase {
    /// Typed times start from today's schedule; "Eintragen" fills the day, "Sichern" stores it.
    func testOneTapWorkday() {
        let app = launch()
        let today = app.buttons["day-\(Self.iso(Date()))"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()

        let quick = app.buttons["quickWorkday"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        XCTAssertFalse(quick.waitForExistence(timeout: 1), "the day is no longer empty")
        app.buttons["Sichern"].tap()

        XCTAssertTrue(app.staticTexts[todaysDefault.times].waitForExistence(timeout: 5))
    }

    func testAdjustBreakBeforeBooking() {
        let app = launch()
        app.buttons["day-\(Self.iso(Date()))"].tap()

        app.buttons["quickBreak"].tap()
        app.buttons["0h 30m"].tap()
        snapshot(app, "quick-workday")
        app.buttons["quickWorkday"].tap()
        XCTAssertTrue(app.staticTexts["Pause 0h 30m"].waitForExistence(timeout: 5))
        app.buttons["Sichern"].tap()

        XCTAssertTrue(app.staticTexts["Pause 0h 30m"].waitForExistence(timeout: 5))
    }

    /// Mode off: the office day of the weekday's schedule is the first, highlighted button.
    func testOfficePresetWithoutTheMode() {
        let day = Self.weekday
        let app = launch()
        open(day, in: app)
        let office = app.buttons["preset-office"]
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        XCTAssertTrue(office.label.contains("Bürotag"), office.label)
        XCTAssertTrue(office.label.contains(Self.times(day)), office.label)
        XCTAssertFalse(app.staticTexts["quickCheck"].exists, "the ArbZG line only in the mode")
        XCTAssertFalse(office.label.contains("Verstoß"), "no ArbZG check without the mode")
        let hours = Self.isFriday(day) ? "5h 00m" : "8h 00m"
        XCTAssertTrue(app.staticTexts["Wochenplan \(hours)"].exists, "the empty day previews the target")
        office.tap()
        app.buttons["Sichern"].tap()
        let row = app.buttons["day-\(Self.iso(day))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(Self.times(day)), row.label)
    }

    /// Mode on: the preset counts at once and is confirmed (no "Passt so"); typed times get a live check.
    func testOfficePresetInTheModeIsConfirmed() {
        let day = Self.weekday
        let app = launch(compliance: day)
        open(day, in: app)
        let check = app.staticTexts["quickCheck"]
        XCTAssertTrue(check.waitForExistence(timeout: 5))
        // The standard schedule has no break: 8 h need 30 min (Friday 5 h need none).
        if Self.isFriday(day) {
            XCTAssertEqual(check.label, "✓ 5:00 h")
        } else {
            XCTAssertEqual(check.label, "Pause zu kurz – mindestens 30 min (§ 4)")
            app.buttons["quickBreak"].tap()
            app.buttons["0:30"].tap()
            XCTAssertEqual(check.label, "✓ 7:30 h · Pause reicht")
        }

        // The standard schedule has no break: 8 h break § 4, and the button says so before booking.
        let office = app.buttons["preset-office"]
        XCTAssertEqual(office.label.contains("Verstoß"), !Self.isFriday(day), office.label)
        XCTAssertEqual(app.buttons["presetBreakHint"].exists, !Self.isFriday(day))
        office.tap()
        XCTAssertTrue(app.staticTexts["dayLegalWork"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayLegalWork"].label, Self.isFriday(day) ? "5:00" : "8:00")
        let banner = app.staticTexts["presetBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        if !Self.isFriday(day) {
            XCTAssertTrue(waitFor { banner.label.contains("Verstoß") }, "no green tick for a violating preset: \(banner.label)")
            XCTAssertFalse(app.buttons["markTravel"].exists, "a plain office day asks no travel question")
        }
        let block = app.buttons["addBlock"]
        reveal(block, in: app)
        XCTAssertFalse(app.buttons["confirmEntry"].exists, "a tapped preset is no proposal")
        app.buttons["Sichern"].tap()

        open(day, in: app)
        XCTAssertTrue(app.staticTexts["dayLegalWork"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["preset-office"].exists)
    }

    /// W4-B1/B2: Mon–Thu of the standard schedule has 8 h without a break. The preset says "Verstoß § 4"
    /// before booking, links to the break settings, the banner is not green and no travel is asked.
    func testViolatingPresetWarnsBeforeBooking() {
        let day = Self.longWeekday
        let app = launch(compliance: day)
        open(day, in: app)
        let office = app.buttons["preset-office"]
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        XCTAssertTrue(office.label.contains("ohne Pause · Verstoß"), office.label)
        XCTAssertTrue(app.buttons["presetBreakHint"].exists)
        office.tap()
        let banner = app.staticTexts["presetBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor { banner.label.contains("Verstoß") }, banner.label)
        XCTAssertFalse(app.buttons["markTravel"].exists, "a plain office day asks no travel question")
    }

    /// After a preset (artboard 8b): the banner undoes it, the chips move the last block's end.
    func testUndoAndAdjustEnd() {
        let day = Self.weekday
        let app = launch(compliance: day)
        open(day, in: app)
        let office = app.buttons["preset-office"]
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        office.tap()
        let banner = app.staticTexts["presetBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        XCTAssertTrue(banner.label.hasPrefix("Bürotag eingetragen"), banner.label)
        let work = app.staticTexts["dayLegalWork"]
        let base = Self.isFriday(day) ? 5 : 8
        XCTAssertEqual(work.label, "\(base):00")

        let plus = app.buttons["endPlus30"]
        reveal(plus, in: app)
        plus.tap()
        app.buttons["endMinus15"].tap()
        // Without the per-day confirmation card the chips sit higher; the summary may scroll away.
        reveal(work, in: app, up: false)
        XCTAssertEqual(work.label, "\(base):15", "the end moved by +0:30 and −0:15")

        let undo = app.buttons["presetUndo"]
        reveal(undo, in: app, up: false)
        undo.tap()
        XCTAssertTrue(office.waitForExistence(timeout: 5), "undone: the day is empty again")
        XCTAssertFalse(banner.exists)
    }

    /// An unsaved quick entry is not lost silently: Abbrechen asks first. Another change of the
    /// entries ends the quick entry (no banner, no undo).
    func testCancelAsksBeforeDiscardingAQuickEntry() {
        let day = Self.weekday
        let app = launch(compliance: day)
        open(day, in: app)
        app.buttons["preset-office"].tap()
        XCTAssertTrue(app.staticTexts["presetBanner"].waitForExistence(timeout: 5))
        app.buttons["Abbrechen"].tap()
        let alert = app.alerts["Eintrag verwerfen?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Weiter bearbeiten"].tap()
        XCTAssertTrue(app.staticTexts["presetBanner"].exists, "still editing")

        let add = app.buttons["addBlock"]
        reveal(add, in: app)
        add.tap()
        let save = app.buttons["blockSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["addBlock"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["presetBanner"].exists, "a second block ends the quick entry")
        XCTAssertFalse(app.buttons["endPlus15"].exists)

        app.buttons["Abbrechen"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "the day was empty and still is unsaved")
        alert.buttons["Verwerfen"].tap()
        XCTAssertTrue(app.buttons["day-\(Self.iso(day))"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["day-\(Self.iso(day))"].label.contains(Self.times(day)), "nothing stored")
    }

    /// "Andere Tagesart" books a whole-day type and closes the editor, as the old buttons did.
    func testOtherDayTypeBooksVacation() {
        let day = Self.weekday
        let app = launch(compliance: day)
        open(day, in: app)
        XCTAssertTrue(app.buttons["otherDayType"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["otherDayType"].label.contains("Ausgleichstag"), app.buttons["otherDayType"].label)
        XCTAssertTrue(app.chooseDayType("vacation"))
        XCTAssertFalse(app.buttons["Sichern"].waitForExistence(timeout: 2), "booking closes the editor")
        XCTAssertTrue(app.buttons["day-\(Self.iso(day))"].label.contains("Urlaub"))
    }

    /// Documentation mode: the swipe books the schedule's times as a proposal that waits for "Passt so".
    func testSwipeOnDocumentedDayIsUnconfirmedProposal() {
        let app = launch(compliance: Date())
        let today = app.buttons["day-\(Self.iso(Date()))"]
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
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 6 {
            if up { app.swipeUp() } else { app.swipeDown() }
            tries += 1
        }
    }

    /// Standard schedule: Friday 08:00–13:00 (5 h), every other day 08:30–16:30 (8 h).
    private var todaysDefault: (times: String, withHalfHourBreak: String) {
        Self.isFriday(Date()) ? ("08:00–13:00", "4h 30m") : ("08:30–16:30", "7h 30m")
    }

    // MARK: Steps

    private func waitFor(_ condition: () -> Bool) -> Bool {
        for _ in 0..<20 {
            if condition() { return true }
            usleep(250_000)
        }
        return condition()
    }

    private func launch(compliance from: Date? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if let from { app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": Self.iso(from)] }
        app.launch()
        return app
    }

    /// Scrolls the month list until the row sits clear of the bars, then opens the editor.
    private func open(_ day: Date, in app: XCUIApplication) {
        let toast = app.descendants(matching: .any)["toast"]
        if toast.exists { _ = toast.waitForNonExistence(timeout: 6) }
        let row = app.buttons["day-\(Self.iso(day))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        var tries = 0
        func placed() -> Bool { row.exists && row.isHittable && (280...620).contains(row.frame.midY) }
        while !placed() && tries < 20 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: row.frame.midY < 280 ? 150 : -150)))
            tries += 1
        }
        row.tap()
        XCTAssertTrue(app.buttons["Sichern"].waitForExistence(timeout: 5), "editor of \(row.identifier)")
    }

    // MARK: Dates

    /// The latest Monday–Friday on or before today in this month, else the first one of the month.
    static var weekday: Date {
        let calendar = Calendar.current
        let today = Date()
        let month = calendar.component(.month, from: today)
        var day = today
        while calendar.component(.month, from: day) == month {
            if (2...6).contains(calendar.component(.weekday, from: day)) { return day }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        day = calendar.date(byAdding: .day, value: 1, to: day)!
        while !(2...6).contains(calendar.component(.weekday, from: day)) { day = calendar.date(byAdding: .day, value: 1, to: day)! }
        return day
    }

    /// The latest Monday–Thursday on or before today in this month, else the first one of the month.
    static var longWeekday: Date {
        let calendar = Calendar.current
        let month = calendar.component(.month, from: Date())
        var day = Date()
        while calendar.component(.month, from: day) == month {
            if (2...5).contains(calendar.component(.weekday, from: day)) { return day }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        day = calendar.date(byAdding: .day, value: 1, to: day)!
        while !(2...5).contains(calendar.component(.weekday, from: day)) { day = calendar.date(byAdding: .day, value: 1, to: day)! }
        return day
    }

    static func isFriday(_ day: Date) -> Bool { Calendar.current.component(.weekday, from: day) == 6 }

    /// The standard schedule's times of a weekday.
    static func times(_ day: Date) -> String { isFriday(day) ? "08:00–13:00" : "08:30–16:30" }

    static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
}
