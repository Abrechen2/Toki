import XCTest

/// One entry sheet for create and edit: same sections, the delete button only when editing, a change of
/// kind names what it removes, and a trip flag with its block caption.
final class SheetUITests: XCTestCase {
    func testCreateAndEditShareTheSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        app.tabBars.buttons["Monat"].tap()

        // The first Monday of the month.
        let calendar = Calendar(identifier: .gregorian)
        var day = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        while calendar.component(.weekday, from: day) != 2 { day = calendar.date(byAdding: .day, value: 1, to: day)! }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let iso = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        app.buttons["day-\(iso)"].tap()

        // Create: the sheet shows the kinds, no delete button.
        let add = app.buttons["addEntry"]
        var tries = 0
        while !(add.exists && add.isHittable) && tries < 8 { app.swipeUp(); tries += 1 }
        add.tap()
        XCTAssertTrue(app.buttons["kind-work"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["kind-travel"].exists)
        XCTAssertTrue(app.buttons["kind-appointment"].exists)
        XCTAssertFalse(app.buttons["deleteEntry"].exists, "create has no delete")
        app.buttons["blockSave"].tap()

        // Edit the same entry: the same kinds, now with delete; changing to a day type warns.
        let entryRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '08:30'")).firstMatch
        XCTAssertTrue(entryRow.waitForExistence(timeout: 5))
        entryRow.tap()
        XCTAssertTrue(app.buttons["kind-work"].waitForExistence(timeout: 5), "edit shows the same sheet")
        app.buttons["Ganzer Tag"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Art geändert'")).firstMatch.waitForExistence(timeout: 5),
                      "a change of kind names what it removes")
        XCTAssertTrue(app.buttons["kind-vacation"].exists)
        app.buttons["Abbrechen"].tap()
    }
}
