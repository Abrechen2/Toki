import XCTest

/// Documentation mode: work on a Sunday opens a replacement-rest obligation; the Friday after it
/// books the rest day against that obligation, which then no longer shows up.
final class ReplacementRestUITests: XCTestCase {
    func testBookRestForSundayWork() {
        let calendar = Calendar.current
        let sunday = Self.firstSunday()
        let friday = calendar.date(byAdding: .day, value: 5, to: sunday)!
        let thursday = calendar.date(byAdding: .day, value: 4, to: sunday)!
        let due = calendar.date(byAdding: .day, value: 13, to: sunday)!
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": Self.iso(sunday)]
        app.launch()

        // Sunday: 1:15 of work.
        open(day: sunday, in: app)
        let add = app.buttons["addBlock"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        reveal(add, in: app)
        add.tap()
        setTime(app, "blockStart", (8, 0))
        setTime(app, "blockEnd", (9, 15))
        app.buttons["blockSave"].tap()
        app.buttons["Sichern"].tap()

        // Friday: the rest day for it.
        open(day: friday, in: app)
        let quick = app.buttons["quickReplacementRest"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        let obligation = app.buttons["obligation-\(Self.iso(sunday))"]
        XCTAssertTrue(obligation.waitForExistence(timeout: 5))
        XCTAssertTrue(obligation.label.contains(Self.dayMonth(due)),
                      "\(obligation.label) shows the deadline Sunday + 13 (\(Self.dayMonth(due)))")
        XCTAssertTrue(app.descendants(matching: .any)["freeSundays"].exists)
        XCTAssertTrue(app.buttons["restSheet-replacementRest"].isSelected, "the sheet shows Ersatzruhetag as chosen")
        obligation.tap()
        XCTAssertTrue(app.staticTexts["restPreviewDebit"].label.contains("−5:00 h (Tagessoll"), "Friday's target debits the account")
        XCTAssertTrue(app.staticTexts["restPreviewRemaining"].label.hasSuffix("0 Ersatzruhetage"),
                      "nothing else stays open after this booking")
        app.buttons["restBook"].tap()

        // Like the other quick buttons, booking closes the editor; the day shows the rest day.
        XCTAssertFalse(app.buttons["restBook"].waitForExistence(timeout: 2))
        open(day: friday, in: app)
        XCTAssertTrue(app.staticTexts["Ersatzruhetag"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayDelta"].label, "−5:00")
        app.buttons["Abbrechen"].tap()

        // The obligation is fulfilled: another day finds none open.
        open(day: thursday, in: app)
        let again = app.buttons["quickReplacementRest"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        again.tap()
        XCTAssertTrue(app.staticTexts["noOpenObligations"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["obligation-\(Self.iso(sunday))"].exists)
    }

    // MARK: Steps

    private func open(day: Date, in app: XCUIApplication) {
        // The confirmation toast of a previous save must be gone before a row is tapped.
        let toast = app.descendants(matching: .any)["toast"]
        if toast.exists { _ = toast.waitForNonExistence(timeout: 6) }
        let row = app.buttons["day-\(Self.iso(day))"]
        // The list opens on today; scroll until the row sits clear of the bars at top and bottom.
        var tries = 0
        func placed() -> Bool { row.exists && row.isHittable && (280...620).contains(row.frame.midY) }
        // Short drags once the row is near: a swipe overshoots the window below the stamping card.
        func drag(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
        }
        while !placed() && tries < 30 {
            if row.exists && row.frame.midY > 620 { drag(0.6, 0.45) }
            else if row.exists && row.frame.midY > -300 { drag(0.45, 0.6) }
            else if tries < 8 || row.exists { app.swipeDown(velocity: .slow) }
            else { app.swipeUp() }
            tries += 1
        }
        XCTAssertTrue(placed(), "day row \(row.identifier) on screen")
        row.tap()
        XCTAssertTrue(app.buttons["Sichern"].waitForExistence(timeout: 5), "editor of \(row.identifier) opened")
    }

    private func setTime(_ app: XCUIApplication, _ id: String, _ time: (Int, Int)) {
        let picker = app.datePickers[id]
        reveal(picker, in: app)
        picker.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.waitForExistence(timeout: 5))
        hour.adjust(toPickerWheelValue: String(format: "%02d", time.0))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", time.1))
        app.buttons["PopoverDismissRegion"].tap()
        XCTAssertTrue(app.buttons["blockSave"].waitForExistence(timeout: 5))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
    }

    /// First Sunday of the current month; Friday after it and the Saturday 13 days later are
    /// ordinary Werktage in all but rare holiday years.
    private static func firstSunday() -> Date {
        let calendar = Calendar.current
        var day = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        while calendar.component(.weekday, from: day) != 1 { day = calendar.date(byAdding: .day, value: 1, to: day)! }
        return day
    }

    private static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "dd.MM."
        return formatter.string(from: date)
    }
}
