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
        app.navigationBars.buttons.element(boundBy: 0).tap()

        reveal(app.buttons["scheduleChanges"], in: app)
        app.buttons["scheduleChanges"].tap()
        app.buttons["addScheduleChange"].tap()
        let monday = app.steppers["target-2"]
        XCTAssertTrue(monday.waitForExistence(timeout: 5))
        monday.buttons.element(boundBy: 1).tap() // 8h 00m -> 8h 15m
        XCTAssertTrue(shows(app, "8h 15m"))
        app.navigationBars.buttons.element(boundBy: 0).tap() // editor
        XCTAssertTrue(shows(app, "37h 15m"))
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
        XCTAssertTrue(shows(app, "37h 15m"))

        // Removed without statements: the planned change stays reachable (review round 2, R2).
        app.navigationBars.buttons.element(boundBy: 0).tap() // editor
        let off = app.switches["complianceToggle"]
        for _ in 0..<8 where !(off.exists && off.isHittable) { app.swipeDown() }
        flip(off)
        XCTAssertTrue(shows(app, "Geplante Wochenplan-Änderungen bleiben"))
        reveal(app.buttons["scheduleChanges"], in: app)
        app.buttons["scheduleChanges"].tap()
        XCTAssertTrue(shows(app, "37h 15m"))
    }

    /// A start a week in the past without entries: the settings warn and the month list shows the
    /// debit of each missing workday (wave 2, W2).
    func testPastStartWarnsAboutMissingWorkdays() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date())
        let from = calendar.date(byAdding: .day, value: -7, to: today)!
        // A past Monday–Friday in the current month (the default schedule has 8 h on these days).
        guard let missing = (1...7).lazy.compactMap({ calendar.date(byAdding: .day, value: -$0, to: today) })
            .first(where: { !calendar.isDateInWeekend($0) && calendar.isDate($0, equalTo: today, toGranularity: .month) })
        else { throw XCTSkip("no past workday in this month") }

        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": Self.iso(from)]
        app.launch()

        let row = app.buttons["day-\(Self.iso(missing))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Kein Eintrag"), row.label)
        XCTAssertNotNil(row.label.range(of: "-[0-9]+h [0-9]{2}m", options: .regularExpression), row.label)

        app.tabBars.buttons["Mehr"].tap()
        app.buttons["editJob"].tap()
        let warning = app.staticTexts["missingWorkdaysWarning"]
        reveal(warning, in: app)
        XCTAssertTrue(warning.label.contains("ohne Eintrag seit"), warning.label)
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

    /// The Form is lazy: scroll until the element exists.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(element.exists, "\(element) not found")
    }

    private func shows(_ app: XCUIApplication, _ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
            .firstMatch.exists
    }
}
