import XCTest

/// A further job: its own colour and usual place, kept apart from the categories.
final class JobsUITests: XCTestCase {
    func testAddAJobAndFindItOnlyUnderJobs() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        app.tab("Mehr").tap()
        app.buttons["jobs"].tap()
        app.buttons["addJob"].tap()
        let name = app.textFields["jobName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Kurierdienst")
        let place = app.textFields["jobPlace"]
        place.tap()
        place.typeText("Lager Nord")
        app.buttons["saveJob"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kurierdienst'")).firstMatch
            .waitForExistence(timeout: 5), "the job is listed")

        app.tab("Mehr").tap() // back to the list
        app.buttons["categories"].tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kurierdienst'")).firstMatch
            .waitForExistence(timeout: 2), "a job is not listed twice as a category")
    }
}
