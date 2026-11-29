import XCTest

/// An imported employer template is filled for the chosen month and offered for sharing.
/// Needs TEST_RUNNER_TOKI_TEMPLATE=<path to an xlsx template on the Mac> (see TemplateFillerTests).
final class TemplateExportUITests: XCTestCase {
    func testFillTemplateForMonth() throws {
        guard let path = ProcessInfo.processInfo.environment["TOKI_TEMPLATE"] else { throw XCTSkip("TOKI_TEMPLATE not set") }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment["TOKI_DEMO"] = "1"
        app.launchEnvironment["TOKI_TEMPLATE"] = path
        app.launch()

        app.tabBars.buttons["Export"].tap()
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let fill = app.buttons["fill-\(name)"]
        _ = fill.waitForExistence(timeout: 3)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("template-before.png"))
        }
        XCTAssertTrue(fill.waitForExistence(timeout: 5), "template listed")
        fill.tap()
        let done = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"]
        if done.waitForExistence(timeout: 10) { done.tap(); _ = done.waitForNonExistence(timeout: 5) }
        let share = app.buttons["shareExport"]
        _ = share.waitForExistence(timeout: 3)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("template-after.png"))
        }
        XCTAssertTrue(share.waitForExistence(timeout: 5), "filled file offered")
        XCTAssertTrue(share.label.contains("\(name) "), share.label)
        XCTAssertTrue(share.label.contains(".xlsx"), share.label)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("template-export.png"))
        }
    }
}
