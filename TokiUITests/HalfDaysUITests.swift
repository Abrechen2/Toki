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

    func testOwnFreeDayCanBeAddedAndIsListed() {
        let app = launch()
        app.tab("Mehr").tap()
        app.buttons["editJob"].tap()
        XCTAssertTrue(app.scrollTo(app.buttons["freeDays"]), "own free days in the job settings")
        app.buttons["freeDays"].tap()
        app.buttons["addFreeDay"].tap()
        let name = app.textFields["freeDayName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Berchtoldstag")
        app.buttons["saveFreeDay"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Berchtoldstag'")).firstMatch.waitForExistence(timeout: 5))
    }

    /// One half day can be booked: "Anzahl Tage" in half steps, and a single day gets "Nur halber Tag".
    func testASingleHalfDayCanBeBooked() {
        let app = launch()
        app.tab("Urlaub").tap()
        app.buttons["quickVacation"].tap()
        app.buttons["Anzahl Tage"].tap()
        let amount = app.steppers["vacationAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        for _ in 0..<9 { amount.buttons.element(boundBy: 0).tap() } // 5 -> 0,5
        let book = app.buttons["bookVacation"]
        XCTAssertEqual(book.label, "0,5 Tage eintragen")
        XCTAssertTrue(app.switches["firstDayHalf"].exists, "one day: the switch says \"Nur halber Tag\"")
        XCTAssertFalse(app.switches["lastDayHalf"].exists)
        book.tap()
        XCTAssertTrue(app.staticTexts["−0,5 d"].waitForExistence(timeout: 5), "half a day taken off the account")
    }
}
