import XCTest

/// Mehr → Zusammenhängende Tage → "Bemerkung statt Pause": the month row shows the remark in place of the break.
final class ListRemarkUITests: XCTestCase {
    func testRemarkReplacesBreakInTheMonthRow() throws {
        // The demo's weekend job (remark "Messe-Aufbau", 30 min break) is the last Saturday before today − 9 days.
        let calendar = Calendar(identifier: .gregorian)
        var day = calendar.date(byAdding: .day, value: -9, to: Date())!
        while calendar.component(.weekday, from: day) != 7 { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        guard calendar.isDate(day, equalTo: Date(), toGranularity: .month) else { throw XCTSkip("the demo day is in the previous month") }
        let iso = String(format: "%04d-%02d-%02d", calendar.component(.year, from: day), calendar.component(.month, from: day),
                         calendar.component(.day, from: day))

        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment["TOKI_DEMO"] = "1"
        app.launch()

        app.tabBars.buttons["Monat"].tap()
        let row = app.buttons["day-\(iso)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Messe-Aufbau"), row.label)
        XCTAssertTrue(row.label.contains("Pause"), "default: the break is shown: \(row.label)")

        // A plain workday without a remark: its break shows now and must be gone with the option on.
        var monday = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        while calendar.component(.weekday, from: monday) != 2 { monday = calendar.date(byAdding: .day, value: 1, to: monday)! }
        let mondayISO = String(format: "%04d-%02d-%02d", calendar.component(.year, from: monday),
                               calendar.component(.month, from: monday), calendar.component(.day, from: monday))
        let plainRow = app.buttons["day-\(mondayISO)"]
        let plainHadBreak = plainRow.exists && plainRow.label.contains("Pause")

        app.tabBars.buttons["Mehr"].tap()
        app.buttons["blocks"].tap()
        let toggle = app.switches["remarkInsteadOfBreak"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")

        app.tabBars.buttons["Monat"].tap()
        let after = app.buttons["day-\(iso)"]
        var tries = 0
        while !after.exists && tries < 8 { app.swipeDown(); tries += 1 }
        XCTAssertTrue(after.waitForExistence(timeout: 5))
        XCTAssertTrue(after.label.contains("Messe-Aufbau"), after.label)
        XCTAssertFalse(after.label.contains("Pause"), "the remark replaces the break: \(after.label)")
        if plainHadBreak {
            let plainAfter = app.buttons["day-\(mondayISO)"]
            var swipes = 0
            while !plainAfter.exists && swipes < 8 { app.swipeDown(); swipes += 1 }
            XCTAssertTrue(plainAfter.exists)
            XCTAssertFalse(plainAfter.label.contains("Pause"), "no remark and no place: nothing instead of the break: \(plainAfter.label)")
        }
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("list-remark.png"))
        }
    }
}
