import XCTest

/// Separate time (e.g. work in Switzerland paid on its own): labelled, outside the overtime account,
/// exported per category with its total.
final class CategoryUITests: XCTestCase {
    func testSeparateCategoryEndToEnd() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] { app.launchEnvironment = ["TOKI_EXPORT_DIR": dir] }
        app.launch()

        // 1. Category "Schweiz", separate from normal work time (the default).
        app.tab("Mehr").tap()
        app.buttons["categories"].tap()
        app.buttons["addCategory"].tap()
        let name = app.textFields["categoryName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Schweiz")
        XCTAssertEqual(app.switches["categoryCounts"].value as? String, "0")
        app.buttons["saveCategory"].tap()

        // 2. Today: quick workday with the default times (Friday 5 h, other days 8 h) in "Schweiz".
        let hours = Calendar.current.component(.weekday, from: Date()) == 6 ? "5h 00m" : "8h 00m"
        app.tab("Monat").tap()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        app.dayRow("\(formatter.string(from: Date()))").tap()
        XCTAssertTrue(app.openEntrySheetFromQuickEntry())
        XCTAssertTrue(app.scrollTo(app.buttons["entryCategory"]))
        app.buttons["entryCategory"].tap()
        app.buttons["Schweiz"].tap()
        app.buttons["blockSave"].tap()
        app.buttons["Sichern"].tap()

        // 3. Labelled, counted apart, overtime account untouched.
        XCTAssertTrue(app.staticTexts["Schweiz"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["\(hours) getrennt"].exists)
        let account = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '0h 00m'")).firstMatch
        XCTAssertTrue(account.exists, "overtime account must stay at 0h 00m")
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("category-month.png"))
        }

        // 4. Export of the category with its total.
        app.tab("Export").tap()
        app.buttons["exportCategory"].tap()
        app.buttons["Schweiz"].tap()
        let total = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", hours)).firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        app.buttons["exportPDF"].tap()
        let done = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"]
        if done.waitForExistence(timeout: 10) { done.tap(); _ = done.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.descendants(matching: .any)["shareExport"].waitForExistence(timeout: 5))
    }
}
