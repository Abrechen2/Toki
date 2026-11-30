import XCTest

/// A user's walk through the day screens: every action has exactly one way in. A second button for
/// the same thing (add an entry, trip switch, book vacation) fails here.
final class OneWayPerActionUITests: XCTestCase {
    private let entryIDs = ["quickEnterTimes", "addBlock", "addEntry"]

    func testEmptyDayHasOneWayToAnEntry() {
        let app = launch()
        openToday(app)
        XCTAssertTrue(app.buttons["quickEnterTimes"].waitForExistence(timeout: 5))
        XCTAssertEqual(visibleEntryButtons(app, scrolling: true), ["quickEnterTimes"],
                       "an empty day offers one way to an entry")
        XCTAssertFalse(app.switches["tripToggle"].exists, "the trip switch is only in the entry sheet")
        XCTAssertEqual(duplicateLabels(app), [], "no two buttons with the same label")
    }

    func testDayWithEntryHasOnePlusEntry() {
        let app = launch()
        openToday(app)
        XCTAssertTrue(app.enterDefaultWorkday())
        XCTAssertEqual(visibleEntryButtons(app, scrolling: true).count, 1, "one \"+ Eintrag\" once the day has an entry")
        XCTAssertFalse(app.switches["tripToggle"].exists, "the trip switch is only in the entry sheet")
        XCTAssertEqual(duplicateLabels(app), [])
    }

    func testVacationIsBookedFromOnePlace() {
        let app = launch()
        app.tab("Monat").tap()
        app.buttons["Hinzufügen"].tap()
        XCTAssertTrue(app.buttons["Eintrag für heute"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Urlaub eintragen"].exists, "vacation is booked in the Urlaub tab")
        app.tap()
        app.tab("Urlaub").tap()
        XCTAssertTrue(app.buttons["quickVacation"].waitForExistence(timeout: 5))
    }

    // MARK: Steps

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        return app
    }

    private func openToday(_ app: XCUIApplication) {
        let iso = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        let row = app.buttons["day-\(iso)"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
    }

    /// Identifiers of entry buttons that exist anywhere on the scrolled day screen.
    private func visibleEntryButtons(_ app: XCUIApplication, scrolling: Bool) -> [String] {
        var found = Set<String>()
        for _ in 0..<8 {
            for id in entryIDs where app.buttons[id].exists { found.insert(id) }
            if scrolling { app.swipeUp() }
        }
        return found.sorted()
    }

    /// Buttons that appear twice with the same label on one screen position (scrolling shows the same
    /// button again, which is not a duplicate).
    private func duplicateLabels(_ app: XCUIApplication) -> [String] {
        var duplicates = Set<String>()
        let skip: Set<String> = ["Abbrechen", "Sichern", ""]
        for _ in 0..<8 {
            var seen = Set<String>()
            for button in app.buttons.allElementsBoundByIndex where button.exists && button.isHittable {
                let label = button.label
                guard !skip.contains(label), !label.hasPrefix("day-"), !label.hasSuffix("Erhöhen"),
                      !label.hasSuffix("Verringern") else { continue }
                if !seen.insert(label).inserted { duplicates.insert(label) }
            }
            app.swipeUp()
        }
        return duplicates.sorted()
    }
}
