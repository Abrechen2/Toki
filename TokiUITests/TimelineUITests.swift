import XCTest

/// Documentation mode: a past day built from three blocks in two time zones (work abroad,
/// passive travel home, work after arrival) shows legal working time and credit separately.
final class TimelineUITests: XCTestCase {
    func testMixedTravelDay() {
        let day = Self.testDay
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": Self.iso(day)]
        app.launch()

        let row = app.dayRow("\(Self.iso(day))")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.buttons["quickEnterTimes"].waitForExistence(timeout: 5), "the same quick entry as without the mode")
        XCTAssertFalse(app.buttons["addBlock"].exists, "the empty day has one add button, the quick one")

        addBlock(app, kind: nil, start: (8, 0), startZone: "Asia/Dubai", end: (12, 0), endZone: nil)
        addBlock(app, kind: "travel", start: (12, 0), startZone: "Asia/Dubai", end: (19, 30),
                 endZone: "Europe/Berlin")
        addBlock(app, kind: nil, start: (19, 45), startZone: nil, end: (21, 0), endZone: nil)

        let travel = Self.travelSeconds(on: day)
        let credit = Self.format(5 * 3600 + 15 * 60 + travel)
        XCTAssertEqual(app.staticTexts["dayLegalWork"].label, "5:15")
        XCTAssertEqual(app.staticTexts["dayCredit"].label, credit)
        XCTAssertTrue(app.staticTexts["dayTravel"].exists, "passive travel has its own column")
        let inline = app.switches.matching(NSPredicate(format: "identifier BEGINSWITH 'inlineLegalWork-'")).firstMatch
        reveal(inline, in: app)
        XCTAssertEqual(inline.value as? String, "0", "travel toggle right in the block")
        // The 15-minute gap after the flight counts as a break until it is marked "keine Pause".
        let notBreak = app.buttons["gapNotBreak"]
        reveal(notBreak, in: app)
        XCTAssertFalse(notBreak.isSelected)
        notBreak.tap()
        XCTAssertTrue(app.buttons["gapNotBreak"].isSelected)
        // Next to the flight the gap belongs to the trip: ArbZG stays, the travel credit grows (§ 2).
        XCTAssertEqual(app.staticTexts["dayLegalWork"].label, "5:15")
        XCTAssertEqual(app.staticTexts["dayCredit"].label, Self.format(5 * 3600 + 15 * 60 + travel + 900))
        XCTAssertEqual(app.staticTexts["gapCountsAs"].label, "zählt als Reise", "the marked gap says what it counts as")
        app.buttons["gapIsBreak"].tap()
        XCTAssertFalse(app.staticTexts["gapCountsAs"].exists)
        // Counted as working time, the flight is part of "Arbeit ArbZG" and leaves the passive column.
        inline.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["dayLegalTravel"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["dayTravel"].exists, "no passive travel next to it")
        XCTAssertEqual(app.staticTexts["dayLegalWork"].label, Self.format(5 * 3600 + 15 * 60 + travel))
        reveal(inline, in: app) // the block moved when the summary changed
        inline.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        for _ in 0..<6 where !app.staticTexts["dayTravel"].exists { app.swipeDown() } // the summary is lazy too
        XCTAssertTrue(app.staticTexts["dayTravel"].waitForExistence(timeout: 5))
        snapshot(app, "timeline-travel-day")
        app.tapToolbar("Sichern")

        app.dayRow(Self.iso(day)).tap()
        XCTAssertTrue(app.staticTexts["dayLegalWork"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayLegalWork"].label, "5:15")
        XCTAssertEqual(app.staticTexts["dayCredit"].label, credit)
        // The passed checks are listed too ("Prüfung ArbZG").
        let check = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Blöcke unter 6 h'")).firstMatch
        reveal(check, in: app)
        XCTAssertTrue(check.exists, "passed check of the day")
    }

    /// A break that no longer lies inside the block blocks saving instead of shortening the block.
    func testBreakOutsideBlockCannotBeSaved() {
        let day = Self.testDay
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": Self.iso(day)]
        app.launch()

        let row = app.dayRow("\(Self.iso(day))")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        reveal(row, in: app)
        row.tap()
        let add = app.newEntryButton
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        reveal(add, in: app)
        add.tap()
        let addBreak = app.buttons["blockAddBreak"]
        reveal(addBreak, in: app)
        addBreak.tap()
        XCTAssertTrue(app.scrollTo(app.buttons["blockSave"]), "save button of the sheet")
        XCTAssertTrue(app.buttons["blockSave"].isEnabled)
        setTime(app, "blockEnd", (8, 30))
        XCTAssertFalse(app.buttons["blockSave"].isEnabled, "break outside the shortened block")
    }

    func testLegacyDayKeepsQuickSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        let row = app.dayRow("\(Self.iso(Date()))")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["quickEnterTimes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["addBlock"].exists)
    }

    // MARK: Steps

    private func addBlock(_ app: XCUIApplication, kind: String?, start: (Int, Int), startZone: String?,
                          end: (Int, Int), endZone: String?) {
        let add = app.newEntryButton
        reveal(add, in: app)
        add.tap()
        XCTAssertTrue(app.buttons["kind-work"].waitForExistence(timeout: 5))
        if let kind { app.buttons["kind-\(kind)"].tap() }
        if let startZone { chooseZone(app, "blockStartZone", startZone) }
        setTime(app, "blockStart", start)
        if let endZone { chooseZone(app, "blockEndZone", endZone) }
        setTime(app, "blockEnd", end)
        app.tapToolbar("blockSave")
        XCTAssertTrue(app.buttons["addBlock"].waitForExistence(timeout: 5))
    }

    private func chooseZone(_ app: XCUIApplication, _ id: String, _ zone: String) {
        let button = app.buttons[id]
        reveal(button, in: app)
        button.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(String(zone.split(separator: "/").last!))
        let cell = app.buttons["zone-\(zone)"]
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        cell.tap()
        XCTAssertTrue(app.buttons["blockSave"].waitForExistence(timeout: 5))
    }

    /// Compact time picker: the tap opens hour and minute wheels in a popover.
    private func setTime(_ app: XCUIApplication, _ id: String, _ time: (Int, Int)) {
        let picker = app.datePickers[id]
        reveal(picker, in: app)
        // Under the sheet's navigation bar the picker counts as hittable, but the tap misses it.
        var tries = 0
        while picker.frame.minY < 140 && tries < 4 { app.swipeDown(); tries += 1 }
        picker.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.waitForExistence(timeout: 5))
        hour.adjust(toPickerWheelValue: String(format: "%02d", time.0))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", time.1))
        app.dismissPopover()
        XCTAssertTrue(app.buttons["blockSave"].waitForExistence(timeout: 5))
    }

    /// The Form is lazy: scroll until the element is on screen.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 12 {
            if tries < 6 { app.swipeUp() } else { app.swipeDown() }
            tries += 1
        }
    }

    // MARK: Expected values

    /// Yesterday when it is in the current month (a past day), otherwise today.
    private static var testDay: Date {
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: Date())!
        return calendar.component(.month, from: yesterday) == calendar.component(.month, from: Date()) ? yesterday : Date()
    }

    /// 12:00 in Dubai to 19:30 in Berlin on `day`; depends on Berlin's daylight saving time.
    private static func travelSeconds(on day: Date) -> Int {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
        func instant(_ hour: Int, _ minute: Int, _ zone: String) -> Date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day,
                                                      hour: hour, minute: minute))!
        }
        return Int(instant(19, 30, "Europe/Berlin").timeIntervalSince(instant(12, 0, "Asia/Dubai")))
    }

    private static func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 3600, seconds % 3600 / 60)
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
