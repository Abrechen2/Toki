import XCTest

/// The optional documentation mode (ArbZG): switch on, rules page, planned schedule change.
final class ComplianceSettingsUITests: XCTestCase {
    func testSwitchOnWithDefaultsAndScheduleChange() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()

        app.tabBars.buttons["Mehr"].tap()
        app.buttons["editJob"].tap()
        let toggle = app.switches["complianceToggle"]
        reveal(toggle, in: app)
        XCTAssertFalse(app.buttons["complianceRules"].exists)
        flip(toggle)

        XCTAssertTrue(app.datePickers["documentationFrom"].waitForExistence(timeout: 5))
        reveal(app.buttons["complianceRules"], in: app)
        app.buttons["complianceRules"].tap()
        XCTAssertTrue(shows(app, "1:1"))
        XCTAssertTrue(app.switches["weekendMinimum"].waitForExistence(timeout: 5))
        XCTAssertTrue(shows(app, "aus"))
        flip(app.switches["weekendMinimum"]) // 8:00 h
        let stepper = app.steppers["weekendMinimumValue"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 5))
        stepper.buttons.element(boundBy: 1).tap() // +15 min
        XCTAssertTrue(shows(app, "8:15"))
        reveal(app.buttons["locationSpan"], in: app)
        XCTAssertTrue(shows(app, "erster bis letzter"))
        XCTAssertTrue(shows(app, "ab Folgetag"), "late-entry setting with its neutral default")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        reveal(app.buttons["scheduleChanges"], in: app)
        app.buttons["scheduleChanges"].tap()
        app.buttons["addScheduleChange"].tap()
        let monday = app.steppers["target-2"]
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        monday.buttons.element(boundBy: 1).tap() // 8:00 -> 8:15 (clock hours while the mode is on)
        XCTAssertTrue(shows(app, "8:15"))
        app.navigationBars.buttons.element(boundBy: 0).tap() // editor
        XCTAssertTrue(shows(app, "37:15 h"))
        app.navigationBars.buttons.element(boundBy: 0).tap() // list
        app.navigationBars.buttons.element(boundBy: 0).tap() // Mehr

        app.buttons["editJob"].tap()
        reveal(app.buttons["complianceRules"], in: app)
        app.buttons["complianceRules"].tap()
        XCTAssertTrue(app.switches["weekendMinimum"].waitForExistence(timeout: 5))
        XCTAssertTrue(shows(app, "8:15"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        reveal(app.buttons["scheduleChanges"], in: app)
        app.buttons["scheduleChanges"].tap()
        XCTAssertTrue(shows(app, "37:15 h"))

        // Removed without statements: everything the mode brought is reset, the planned change too
        // (owner decision D1).
        app.navigationBars.buttons.element(boundBy: 0).tap() // editor
        let off = app.switches["complianceToggle"]
        for _ in 0..<8 where !(off.exists && off.isHittable) { app.swipeDown() }
        flip(off)
        XCTAssertTrue(shows(app, "Der Nachweis wird komplett entfernt"))
        XCTAssertFalse(app.buttons["scheduleChanges"].exists, "no planned change left")
    }

    /// Moving the start a week back: the settings explain the debit of the newly counted workdays and
    /// the month list shows it on each missing day (wave 2, W2; review round 2, R4).
    func testPastStartWarnsAboutMissingWorkdays() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date())
        // The earliest past workday of the last week in this month: not a weekend, not a holiday in
        // Bavaria (the default region), so it is a scheduled workday without an entry.
        guard let missing = (1...7).reversed().compactMap({ calendar.date(byAdding: .day, value: -$0, to: today) })
            .first(where: { !calendar.isDateInWeekend($0) && !Self.isBavarianHoliday($0, calendar)
                && calendar.isDate($0, equalTo: today, toGranularity: .month) })
        else { throw XCTSkip("no past workday in this month") }

        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1"] // from today
        app.launch()

        app.tabBars.buttons["Mehr"].tap()
        app.buttons["editJob"].tap()
        pick(missing, in: "documentationFrom", app: app)
        pick(missing, in: "accountRulesFrom", app: app)
        let warning = app.staticTexts["missingWorkdaysWarning"]
        reveal(warning, in: app)
        XCTAssertTrue(warning.label.contains("ohne Eintrag seit"), warning.label)
        app.navigationBars.buttons.element(boundBy: 0).tap() // Mehr, the edit is saved

        app.tabBars.buttons["Monat"].tap()
        let row = app.buttons["day-\(Self.iso(missing))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Kein Eintrag"), row.label)
        XCTAssertNotNil(row.label.range(of: "−[0-9]+:[0-9]{2}", options: .regularExpression), row.label)
    }

    /// Compact date picker: opens a calendar popover; the day button's label is "<Wochentag>, <d>. <Monat>".
    private func pick(_ date: Date, in id: String, app: XCUIApplication) {
        let picker = app.datePickers[id]
        reveal(picker, in: app)
        picker.tap()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "d. MMMM"
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(formatter.string(from: date))"))
            .firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5), "day \(formatter.string(from: date)) in the calendar")
        day.tap()
        app.buttons["PopoverDismissRegion"].tap()
    }

    /// Statutory holidays in Bavaria (fixed dates and those that follow Easter).
    private static func isBavarianHoliday(_ date: Date, _ calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let fixed = [(1, 1), (1, 6), (5, 1), (8, 15), (10, 3), (11, 1), (12, 25), (12, 26)]
        if fixed.contains(where: { $0.0 == parts.month && $0.1 == parts.day }) { return true }
        // Easter Sunday (anonymous Gregorian algorithm).
        let y = parts.year!, a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451
        let easter = calendar.date(from: DateComponents(year: y, month: (h + l - 7 * m + 114) / 31,
                                                        day: (h + l - 7 * m + 114) % 31 + 1))!
        return [-2, 1, 39, 50, 60].contains { calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: $0, to: easter)!) }
    }

    private static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// A tap in the middle of a Form toggle hits the label; the switch sits at the trailing edge.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    /// The Form is lazy: scroll until the element exists, down first, then back up (after returning from a
    /// pushed page the list may sit below the element).
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < 14 {
            if swipes < 7 { app.swipeUp() } else { app.swipeDown() }
            swipes += 1
        }
        XCTAssertTrue(element.exists, "\(element) not found")
    }

    private func shows(_ app: XCUIApplication, _ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
            .firstMatch.exists
    }
}
