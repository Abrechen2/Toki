import XCTest

/// A doctor's appointment block: added in the day editor and shown in the month row. That it lowers the
/// day's target (no minus hours) is covered by AppointmentTests in the core package.
final class AppointmentUITests: XCTestCase {
    func testAppointmentBlockIsAddedAndShown() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        app.tabBars.buttons["Monat"].tap()

        // The first Monday of the month has the schedule's 8 h target (08:30–16:30 default).
        let calendar = Calendar(identifier: .gregorian)
        var day = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        while calendar.component(.weekday, from: day) != 2 { day = calendar.date(byAdding: .day, value: 1, to: day)! }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let iso = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)

        let row = app.buttons["day-\(iso)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()

        let add = app.buttons["Eintrag hinzufügen"]
        var tries = 0
        while !(add.exists && add.isHittable) && tries < 8 { app.swipeUp(); tries += 1 }
        add.tap()
        app.buttons["Arzttermin"].tap()
        XCTAssertTrue(app.staticTexts["Bezahlte Zeit ohne Minusstunden: das Soll des Tages sinkt um die Dauer. Zählt nicht als Arbeitszeit."]
            .waitForExistence(timeout: 5), "appointment editor explains itself")
        app.buttons["Übernehmen"].tap()
        app.buttons["Sichern"].tap()

        let after = app.buttons["day-\(iso)"]
        XCTAssertTrue(after.waitForExistence(timeout: 5))
        XCTAssertTrue(after.label.contains("Arzttermin"), after.label)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("appointment.png"))
        }
    }
}
