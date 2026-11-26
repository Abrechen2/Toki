import XCTest

/// On a documented day that already has entries, the entry sheet offers the category for Arbeit.
/// Needs TEST_RUNNER_TOKI_SNAPSHOT=<backup with a category and the documentation mode> (never committed).
final class CategoryEntryUITests: XCTestCase {
    func testCategoryEntryOnADayWithEntries() throws {
        guard let path = ProcessInfo.processInfo.environment["TOKI_SNAPSHOT"] else { throw XCTSkip("TOKI_SNAPSHOT not set") }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment["TOKI_SNAPSHOT"] = path
        app.launch()
        app.tabBars.buttons["Monat"].tap()

        // A day of the current month that has an entry (its row names a time range).
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-' AND label CONTAINS ':'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "a day with times")
        rows.firstMatch.tap()

        let add = app.buttons["addBlock"]
        var tries = 0
        while !(add.exists && add.isHittable) && tries < 10 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(add.isHittable, "documented timeline with the Eintrag button")
        add.tap()
        XCTAssertTrue(app.buttons["kind-work"].waitForExistence(timeout: 5), "the entry sheet")
        XCTAssertTrue(app.buttons["entryCategory"].waitForExistence(timeout: 5), "the category picker is under Details for Arbeit")
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("category-entry.png"))
        }
        app.buttons["Abbrechen"].tap()
    }
}
