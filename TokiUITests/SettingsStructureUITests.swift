import XCTest

/// The settings from a user's view: one way to each setting, grouped by purpose.
final class SettingsStructureUITests: XCTestCase {
    private func launch(compliance: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if compliance { app.launchEnvironment = ["TOKI_COMPLIANCE": "1"] }
        app.launch()
        app.tab("Mehr").tap()
        return app
    }

    func testMoreGroupsByPurposeAndBackupIsOnePlace() {
        let app = launch(compliance: false)
        for id in ["editJob", "automatic", "categories", "presets", "blocks", "pdfDesign", "dataBackup"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5), id)
        }
        XCTAssertFalse(app.buttons["restoreBackup"].exists, "backup files live on the backup page, not in the list")
        XCTAssertFalse(app.buttons["officeSettings"].exists, "the place is reached through Automatik")
        app.buttons["dataBackup"].tap()
        XCTAssertTrue(app.buttons["restoreBackup"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pickBackupFolder"].exists, "the automatic backup is on the same page")
    }

    func testRulesHaveOneLinkAndAutomaticThingsAreInAutomatik() {
        let app = launch(compliance: true)
        app.buttons["editJob"].tap()
        XCTAssertTrue(app.scrollTo(app.buttons["complianceRules"]), "one link to the rules")
        XCTAssertFalse(app.buttons["complianceCheckRules"].exists, "no second link to the same page")
        app.buttons["complianceRules"].tap()
        XCTAssertTrue(app.switches["weekendMinimum"].waitForExistence(timeout: 5), "account rules on the rules page")
        XCTAssertFalse(app.switches["autoBreak"].exists, "the automatic break is under Automatik")
    }

    func testAutomatikHoldsPlaceBreakAndStamping() {
        let app = launch(compliance: true)
        app.buttons["automatic"].tap()
        XCTAssertTrue(app.buttons["officeSettings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.scrollTo(app.switches["autoBreak"]), "automatic break")
        XCTAssertTrue(app.scrollTo(app.buttons["locationSpan"]), "stamping by location")
    }

    func testExportAndDesignHoldsPdfDesignAndTemplates() {
        let app = launch(compliance: false)
        app.buttons["pdfDesign"].tap()
        XCTAssertTrue(app.buttons["statementDesign"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["templates"].exists)
    }

    func testLegalBasisIsStatedWhereTheModeIsExplained() {
        let app = launch(compliance: true)
        app.buttons["editJob"].tap()
        XCTAssertTrue(app.scrollTo(app.staticTexts["legalNoticeSwitch"]), "notice at the switch")
        XCTAssertTrue(app.staticTexts["legalNoticeSwitch"].label.contains("Arbeitszeitgesetz"))
        XCTAssertTrue(app.scrollTo(app.buttons["complianceRules"]))
        app.buttons["complianceRules"].tap()
        XCTAssertTrue(app.scrollTo(app.staticTexts["legalNotice"]), "notice under the statutory limits")
        XCTAssertTrue(app.staticTexts["legalNotice"].label.contains("keine Gewähr"))
    }
}
