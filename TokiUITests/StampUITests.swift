import XCTest

/// Documentation mode: stamping in, switching the activity and stamping out on the month page.
final class StampUITests: XCTestCase {
    private func shows(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testStampInSwitchAndOut() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_COMPLIANCE": "1"]
        app.launch()

        let stampIn = app.buttons["stampIn"]
        XCTAssertTrue(stampIn.waitForExistence(timeout: 5))
        stampIn.tap()
        XCTAssertTrue(shows(app, "seit").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["stampBreak"].exists)
        snapshot(app, "stamp-running")

        let activity = app.buttons["stampActivity"]
        XCTAssertTrue(activity.label.contains("Arbeit"), activity.label)
        activity.tap()
        XCTAssertTrue(app.buttons["Geschäftsessen"].waitForExistence(timeout: 5))
        let travel = app.buttons["Reise passiv"]
        XCTAssertTrue(travel.exists)
        travel.tap()
        XCTAssertTrue(app.buttons["stampActivity"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["stampActivity"].label.contains("Reise passiv"), app.buttons["stampActivity"].label)

        app.buttons["stampOut"].tap()
        XCTAssertTrue(stampIn.waitForExistence(timeout: 5))
        let blocks = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{2}:[0-9]{2}–[0-9]{2}:[0-9]{2}$"))
        XCTAssertEqual(blocks.count, 2, "work block and travel block in today's row")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    func testCardHiddenWithoutTheMode() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stampIn"].exists)
    }
}
