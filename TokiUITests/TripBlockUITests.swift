import XCTest

/// Two consecutive days marked as business trip show as one block with its night in the month list.
final class TripBlockUITests: XCTestCase {
    func testTwoTripDaysFormOneBlock() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        app.tab("Monat").tap()

        let first = isoDay(1), second = isoDay(2)
        for iso in [first, second] {
            let row = app.dayRow("\(iso)")
            XCTAssertTrue(row.waitForExistence(timeout: 5), iso)
            row.tap()
            // The trip switch lives only in the entry sheet.
            let add = app.newEntryButton
            var tries = 0
            while !(add.exists && add.isHittable) && tries < 10 { app.swipeUp(); tries += 1 }
            add.tap()
            let toggle = app.switches["tripToggle"]
            XCTAssertTrue(app.buttons["blockSave"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.scrollTo(toggle), "the trip switch is in the entry sheet")
            // The row is wide: the switch sits at its right end.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, "1", "the switch did not flip on \(iso)")
            app.tapToolbar("blockSave")
            app.tapToolbar("Sichern")
        }

        // The row is one button, so the caption is part of its label.
        let head = app.dayRow("\(first)")
        XCTAssertTrue(head.waitForExistence(timeout: 5))
        snapshot(app, "trip-block")
        XCTAssertTrue(head.label.contains("Dienstreise · 2 Tage · 1 Übernachtung"), head.label)
        XCTAssertFalse(app.dayRow("\(second)").label.contains("Dienstreise · "), "only the first day carries the caption")
    }

    private func isoDay(_ day: Int) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, day)
    }

    /// Writes a PNG when SCREENSHOT_DIR is set (pass TEST_RUNNER_SCREENSHOT_DIR to xcodebuild).
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
}
