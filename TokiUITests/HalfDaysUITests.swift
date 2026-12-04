import XCTest

/// Half days: the year-end rule in the settings and the half first / last day of a quick vacation.
final class HalfDaysUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        return app
    }

    func testYearEndRuleCanBeSetAndShowsItsStartDate() {
        let app = launch()
        app.tab("Mehr").tap()
        app.buttons["editJob"].tap()
        let rule = app.buttons["yearEndRule"]
        XCTAssertTrue(app.scrollTo(rule), "the year-end rule in the job settings")
        XCTAssertFalse(app.datePickers["yearEndFrom"].exists, "off: no start date")
        rule.tap()
        app.buttons["Halber Tag frei"].tap()
        XCTAssertTrue(app.datePickers["yearEndFrom"].waitForExistence(timeout: 5), "a rule needs a start date")
    }

    func testQuickVacationOffersHalfFirstAndLastDay() {
        let app = launch()
        app.tab("Urlaub").tap()
        app.buttons["quickVacation"].tap()
        XCTAssertTrue(app.switches["firstDayHalf"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["lastDayHalf"].exists)
        app.switches["firstDayHalf"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(app.switches["firstDayHalf"].value as? String, "1")
    }
}
