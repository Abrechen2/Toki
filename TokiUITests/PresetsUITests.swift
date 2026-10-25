import XCTest

/// Mehr → Vorlagen (wave 4, artboard 8d): an own preset shows up on empty days and counts its
/// uses; "Als Vorlage sichern" makes one from a finished day.
final class PresetsUITests: XCTestCase {
    func testOwnPresetAndSaveDayAsPreset() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()

        // A new preset from the schedule's times.
        openPresets(app)
        app.buttons["addPreset"].tap()
        let name = app.textFields["presetName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Kurzer Tag")
        app.buttons["presetSave"].tap()
        let row = app.buttons["ownPreset-Kurzer Tag"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("0×"), row.label)
        let lastDay = app.switches["lastDayPreset"]
        XCTAssertEqual(lastDay.value as? String, "1", "on by default")
        lastDay.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(lastDay.value as? String, "0")

        // On an empty weekday it is offered after the office day; booking counts one use.
        let day = QuickWorkdayUITests.weekday
        app.tabBars.buttons["Monat"].tap()
        let dayRow = app.buttons["day-\(QuickWorkdayUITests.iso(day))"]
        XCTAssertTrue(dayRow.waitForExistence(timeout: 5))
        dayRow.tap()
        let own = app.buttons["preset-Kurzer Tag"]
        XCTAssertTrue(own.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["preset-office"].exists)
        own.tap()
        XCTAssertTrue(app.staticTexts["presetBanner"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["presetBanner"].label, "Kurzer Tag eingetragen")
        app.buttons["Sichern"].tap()

        openPresets(app)
        XCTAssertTrue(app.buttons["ownPreset-Kurzer Tag"].label.contains("1×"), app.buttons["ownPreset-Kurzer Tag"].label)

        // The booked day becomes a second preset.
        app.tabBars.buttons["Monat"].tap()
        let toast = app.descendants(matching: .any)["toast"]
        if toast.exists { _ = toast.waitForNonExistence(timeout: 6) }
        dayRow.tap()
        let saveAs = app.buttons["saveAsPreset"]
        XCTAssertTrue(app.buttons["Sichern"].waitForExistence(timeout: 5))
        for _ in 0..<8 where !(saveAs.exists && saveAs.isHittable) { app.swipeUp() }
        saveAs.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Vom Tag")
        app.alerts.buttons["Sichern"].tap()
        XCTAssertTrue(app.staticTexts["toast"].waitForExistence(timeout: 5))
        app.buttons["Abbrechen"].tap()
        openPresets(app)
        XCTAssertTrue(app.buttons["ownPreset-Vom Tag"].waitForExistence(timeout: 5))
    }

    private func openPresets(_ app: XCUIApplication) {
        app.tabBars.buttons["Mehr"].tap()
        let link = app.buttons["presets"]
        if !link.waitForExistence(timeout: 2) {
            // Already on the page (the tab keeps its navigation).
            XCTAssertTrue(app.buttons["addPreset"].waitForExistence(timeout: 5))
            return
        }
        link.tap()
        XCTAssertTrue(app.buttons["addPreset"].waitForExistence(timeout: 5))
    }
}
