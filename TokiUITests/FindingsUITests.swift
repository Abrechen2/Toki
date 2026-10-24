import XCTest

/// Documentation mode: a 14-hour day without breaks shows its violations, asks about passive
/// travel and records a reason, the § 14 flag and the date the employer was informed; the
/// month row then carries a red badge naming the problem ("über 10 h"). Nothing of this blocks saving.
final class FindingsUITests: XCTestCase {
    func testLongDayAsksForTravelAndRecordsReason() {
        let day = Self.testDay
        let iso = Self.iso(day)
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": iso]
        app.launch()

        let row = app.buttons["day-\(iso)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["arbzgBadge"].exists, "the header shows the mode is on")
        let title = app.staticTexts["monthTitle"]
        XCTAssertTrue(title.exists && title.isHittable, "the month name stays next to the badge")
        XCTAssertEqual(title.label, Self.monthTitle(Date()))
        XCTAssertTrue(app.descendants(matching: .any)["average24Weeks"].exists, "24-week average tile")
        reveal(row, in: app)
        row.tap()
        addLongBlock(app)

        let card = app.descendants(matching: .any)["findingsCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'über 10 h'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["markTravel"].exists)
        XCTAssertFalse(app.textFields["violationReason"].exists, "violations wait until the travel question is answered")
        snapshot(app, "findings-long-day")

        app.buttons["notTravel"].tap()
        XCTAssertFalse(app.buttons["markTravel"].waitForExistence(timeout: 2), "the travel question is answered")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the reason field gets the focus")
        let reason = app.textFields["violationReason"]
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        reveal(reason, in: app)
        reason.tap()
        reason.typeText("Abnahme beim Kunden\n")
        flip(app.switches["emergency14"], in: app)
        flip(app.switches["employerInformed"], in: app)
        XCTAssertEqual(app.switches["emergency14"].value as? String, "1")
        XCTAssertEqual(app.switches["employerInformed"].value as? String, "1")
        let via = app.textFields["employerInformedVia"]
        reveal(via, in: app)
        via.tap()
        via.typeText("E-Mail\n")
        XCTAssertTrue(card.exists, "a reason never removes the violations")
        app.buttons["Sichern"].tap()

        let badge = app.descendants(matching: .any)["dayBadge-\(iso)"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertEqual(badge.label, "über 10 h", "the badge names the problem")

        reveal(row, in: app)
        row.tap()
        let saved = app.textFields["violationReason"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "Abnahme beim Kunden")
        XCTAssertEqual(app.switches["emergency14"].value as? String, "1")
        XCTAssertEqual(app.textFields["employerInformedVia"].value as? String, "E-Mail")
    }

    /// "Reiseabschnitt markieren" splits the block; the travel part leaves the ArbZG working time.
    func testMarkTravelSplitsTheBlock() {
        let iso = Self.iso(Self.testDay)
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": iso]
        app.launch()

        let row = app.buttons["day-\(iso)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reveal(row, in: app)
        row.tap()
        addLongBlock(app)
        let mark = app.buttons["markTravel"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        mark.tap()
        XCTAssertTrue(app.buttons["travelSplitSave"].waitForExistence(timeout: 5))
        setTime(app, "travelStart", (12, 0), done: "travelSplitSave")
        app.buttons["travelSplitSave"].tap()

        XCTAssertTrue(app.staticTexts["dayLegalWork"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayLegalWork"].label, "4:00")
        XCTAssertFalse(app.buttons["markTravel"].exists, "a travel entry ends the question")

        // The row shows the credit (4 h work + 10 h travel 1:1) with the ArbZG time below (W4).
        app.buttons["Sichern"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("14:00"), row.label)
        XCTAssertTrue(row.label.contains("ArbZG 4:00"), row.label)
    }

    // MARK: Steps

    private func addLongBlock(_ app: XCUIApplication) {
        let add = app.buttons["addBlock"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        reveal(add, in: app)
        add.tap()
        setTime(app, "blockStart", (8, 0))
        setTime(app, "blockEnd", (22, 0))
        app.buttons["blockSave"].tap()
    }

    /// Compact time picker: the tap opens hour and minute wheels in a popover.
    private func setTime(_ app: XCUIApplication, _ id: String, _ time: (Int, Int), done: String = "blockSave") {
        let picker = app.datePickers[id]
        reveal(picker, in: app)
        picker.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.waitForExistence(timeout: 5))
        hour.adjust(toPickerWheelValue: String(format: "%02d", time.0))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", time.1))
        app.buttons["PopoverDismissRegion"].tap()
        XCTAssertTrue(app.buttons[done].waitForExistence(timeout: 5))
    }

    private func flip(_ toggle: XCUIElement, in app: XCUIApplication) {
        reveal(toggle, in: app)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    /// The Form is lazy: scroll until the element is on screen.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
    }

    /// Yesterday when it is in the current month (a past day), otherwise today.
    private static var testDay: Date {
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: Date())!
        return calendar.component(.month, from: yesterday) == calendar.component(.month, from: Date()) ? yesterday : Date()
    }

    /// "Oktober 2026".
    private static func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: date)
    }

    private static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
}
