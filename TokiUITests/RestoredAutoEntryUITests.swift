import XCTest

/// After restoring a backup, automatic entries exist without the raw stays behind them.
/// Recomputing recent days at launch must not delete them.
final class RestoredAutoEntryUITests: XCTestCase {
    func testAutomaticEntryWithoutStaysSurvivesLaunch() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let yesterday = formatter.string(from: Date()) // today: yesterday is in the previous month on the 1st

        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_RESTORED_AUTO_DAY": yesterday, "TOKI_OFFICE": "48.0,11.0,150"]
        app.launch()

        XCTAssertTrue(app.staticTexts["08:00–16:30"].waitForExistence(timeout: 5),
                      "automatic entry from the backup was deleted at launch")
    }

    /// An automatic entry from before the office place existed gets "Büro" at launch.
    func testAutomaticEntryWithoutPlaceGetsTheOfficePlace() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let yesterday = formatter.string(from: Date()) // today: yesterday is in the previous month on the 1st

        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_RESTORED_AUTO_DAY": yesterday, "TOKI_OFFICE": "48.0,11.0,150",
                                 "TOKI_COMPLIANCE": "1"]
        app.launch()

        let row = app.dayRow(yesterday)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let block = app.buttons.matching(NSPredicate(format: "label CONTAINS '08:00'")).firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 5), "the automatic block")
        block.tap()
        let place = app.textFields["blockPlace"]
        XCTAssertTrue(app.scrollTo(place), "the place field of the entry")
        XCTAssertEqual(place.value as? String, "Büro")
    }
}
