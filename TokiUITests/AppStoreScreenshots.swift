import XCTest

/// App Store screenshots with made-up demo data. Runs only with TEST_RUNNER_SCREENSHOT_DIR set;
/// use a 6.9" simulator (iPhone 17 Pro Max, 1320×2868) and a fixed status bar.
final class AppStoreScreenshots: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"]
        try XCTSkipUnless(path != nil && ProcessInfo.processInfo.environment["STORE_SCREENSHOTS"] == "1")
        dir = URL(fileURLWithPath: path!)
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        sleep(1)
        try? app.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
    }

    func testStoreScreenshots() {
        let app = XCUIApplication()
        let language = ProcessInfo.processInfo.environment["STORE_LANGUAGE"] ?? "de"
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(\(language))",
                               "-AppleLocale", language == "de" ? "de_DE" : "en_US"]
        app.launchEnvironment = ["TOKI_DEMO": "1"]
        app.launch()
        let tabs = app.tabBars.buttons
        let cancel = app.buttons[language == "de" ? "Abbrechen" : "Cancel"].firstMatch

        // The list starts centred on today, so tomorrow is visible: quick entry first.
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let tomorrow = app.buttons["day-\(formatter.string(from: Date().addingTimeInterval(86400)))"]
        if tomorrow.waitForExistence(timeout: 3) {
            tomorrow.tap()
            XCTAssertTrue(app.buttons["quickEnterTimes"].waitForExistence(timeout: 5))
            shot(app, "2-quick-entry")
            app.buttons["quickEnterTimes"].tap()
            XCTAssertTrue(app.buttons["blockSave"].waitForExistence(timeout: 5))
            shot(app, "7-entry")
            app.tapToolbar(language == "de" ? "Abbrechen" : "Cancel")
            cancel.tap()
        }

        // Last month is fully filled; early in a month the current one shows only a few days.
        let previousMonth = app.buttons[language == "de" ? "Vorheriger Monat" : "Previous month"]
        if previousMonth.waitForExistence(timeout: 3), Calendar.current.component(.day, from: Date()) < 15 { previousMonth.tap() }
        shot(app, "1-month")

        tabs.element(boundBy: 1).tap()
        shot(app, "3-vacation")

        app.buttons["quickVacation"].tap()
        XCTAssertTrue(app.buttons["bookVacation"].waitForExistence(timeout: 5))
        app.buttons[language == "de" ? "Anzahl Tage" : "Number of days"].tap()
        shot(app, "4-quick-vacation")
        cancel.tap()

        tabs.element(boundBy: 2).tap()
        shot(app, "5-overview")

        tabs.element(boundBy: 4).tap()
        app.openOfficeSettings()
        XCTAssertTrue(app.descendants(matching: .any)["officeMap"].waitForExistence(timeout: 10))
        sleep(3) // map tiles
        shot(app, "6-location")

        app.terminate()
        // Month close of the documentation mode (own demo data).
        let close = XCUIApplication()
        close.launchArguments = app.launchArguments
        close.launchEnvironment = ["TOKI_DESIGN_DEMO": "1"]
        close.launch()
        close.tab(language == "de" ? "Mehr" : "More").tap()
        XCTAssertTrue(close.buttons["automatic"].waitForExistence(timeout: 5))
        shot(close, "9-more")
        close.tab("Export").tap()
        let monthFormatter = DateFormatter()
        monthFormatter.dateFormat = "yyyy-MM"
        let lastMonth = Calendar.current.date(byAdding: .month, value: -1, to: Date())!
        let row = close.buttons["close-\(monthFormatter.string(from: lastMonth))"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(close.buttons["previewStatement"].waitForExistence(timeout: 5))
        shot(close, "8-close")
    }
}
