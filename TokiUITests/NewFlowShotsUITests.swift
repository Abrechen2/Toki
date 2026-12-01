import XCTest

/// Screenshots of the reorganised settings and the month close, written to SCREENSHOT_DIR (no assertions
/// beyond reaching each screen). Pass TEST_RUNNER_SCREENSHOT_DIR to xcodebuild.
final class NewFlowShotsUITests: XCTestCase {
    private var dir: URL?

    override func setUp() {
        dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        guard let dir else { return }
        sleep(1)
        try? app.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
    }

    func testSettingsAndCloseScreens() throws {
        try XCTSkipIf(dir == nil, "SCREENSHOT_DIR not set")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE_DEMO": "1"]
        app.launch()

        app.tab("Mehr").tap()
        XCTAssertTrue(app.buttons["automatic"].waitForExistence(timeout: 5))
        shot(app, "1-mehr")
        app.buttons["automatic"].tap()
        XCTAssertTrue(app.buttons["officeSettings"].waitForExistence(timeout: 5))
        shot(app, "2-automatik")
        app.tab("Mehr").tap()
        app.buttons["dataBackup"].tap()
        XCTAssertTrue(app.buttons["restoreBackup"].waitForExistence(timeout: 5))
        shot(app, "3-sicherung")
        app.tab("Mehr").tap()
        app.buttons["jobs"].tap()
        XCTAssertTrue(app.buttons["addJob"].waitForExistence(timeout: 5))
        shot(app, "4-jobs")

        app.tab("Export").tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'close-'")).element(boundBy: 0)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        shot(app, "5-export-liste")
        let last = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'close-'")).element(boundBy: 1)
        (last.exists ? last : row).tap()
        XCTAssertTrue(app.buttons["previewStatement"].waitForExistence(timeout: 5))
        shot(app, "6-abschluss-vorher")
        app.swipeUp()
        shot(app, "7-abschluss-vorher-2")
        app.swipeDown()
        app.keepStatement()
        XCTAssertTrue(app.staticTexts["statementVersion"].waitForExistence(timeout: 5))
        shot(app, "8-abschluss-festgehalten")
        app.swipeUp()
        shot(app, "9-abschluss-festgehalten-2")
    }
}
