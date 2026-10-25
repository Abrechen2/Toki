import XCTest

/// Month list "Auswählen" (wave 4, artboard 8c): only empty days can be ticked; the office day
/// books each of them with its own weekday's schedule.
final class MonthSelectionUITests: XCTestCase {
    func testSelectEmptyDaysAndBookOfficeDays() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1", "TOKI_COMPLIANCE_FROM": Self.iso(Self.lastMonthStart)]
        app.launch()

        let previous = app.buttons["Vorheriger Monat"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        startSelection(app)
        XCTAssertTrue(app.staticTexts["Leere Tage antippen, dann einmal eintragen."].exists)

        app.buttons["selectAllEmpty"].tap()
        let count = app.staticTexts["selectionCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        let selected = Int(count.label.split(separator: " ").first ?? "") ?? 0
        XCTAssertGreaterThan(selected, 10, count.label)
        let book = app.buttons["bookOffice"]
        XCTAssertTrue(book.label.hasPrefix("Als Bürotag eintragen"), book.label)
        let late = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'gelten als nachgetragen'")).firstMatch
        XCTAssertTrue(late.exists, "past days count as entered late")
        book.tap()

        let toast = app.staticTexts["toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertEqual(toast.label, "\(selected) Tage eingetragen")
        XCTAssertFalse(app.buttons["endSelection"].exists, "booking ends the selection")

        // Nothing empty is left to select.
        startSelection(app)
        app.buttons["selectAllEmpty"].tap()
        XCTAssertEqual(app.staticTexts["selectionCount"].label, "0 Tage ausgewählt")
        XCTAssertFalse(app.buttons["bookOffice"].isEnabled)
        app.buttons["endSelection"].tap()
        XCTAssertTrue(app.buttons["Hinzufügen"].waitForExistence(timeout: 5))
    }

    /// A tapped row is ticked; a day with entries cannot be.
    func testTapTicksOnlyEmptyDays() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        let day = QuickWorkdayUITests.weekday
        let row = app.buttons["day-\(QuickWorkdayUITests.iso(day))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        startSelection(app)
        row.tap()
        XCTAssertTrue(row.isSelected)
        XCTAssertEqual(app.staticTexts["selectionCount"].label, "1 Tag ausgewählt")
        row.tap()
        XCTAssertFalse(row.isSelected)
        row.tap()
        app.buttons["bookOffice"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(QuickWorkdayUITests.times(day)), row.label)

        startSelection(app)
        XCTAssertFalse(row.isEnabled, "a day with entries is not selectable")
    }

    private func startSelection(_ app: XCUIApplication) {
        let toast = app.descendants(matching: .any)["toast"]
        if toast.exists { _ = toast.waitForNonExistence(timeout: 6) }
        app.buttons["Hinzufügen"].tap()
        let start = app.buttons["startSelection"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["endSelection"].waitForExistence(timeout: 5))
    }

    private static var lastMonthStart: Date {
        let calendar = Calendar.current
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        return calendar.date(byAdding: .month, value: -1, to: thisMonth)!
    }

    private static func iso(_ date: Date) -> String { QuickWorkdayUITests.iso(date) }
}
