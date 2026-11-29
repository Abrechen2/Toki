import PDFKit
import XCTest

/// Export → PDF erstellen for a month gives the landscape work-time statement, not the old portrait list.
final class ExportLandscapeUITests: XCTestCase {
    func testMonthPDFIsTheLandscapeStatement() throws {
        let export = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: export, withIntermediateDirectories: true)
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment["TOKI_DEMO"] = "1"
        app.launchEnvironment["TOKI_EXPORT_DIR"] = export.path
        app.launch()

        app.tabBars.buttons["Export"].tap()
        app.buttons["exportPDF"].tap()
        let done = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"]
        if done.waitForExistence(timeout: 10) { done.tap(); _ = done.waitForNonExistence(timeout: 5) }
        XCTAssertTrue(app.buttons["shareExport"].waitForExistence(timeout: 10))

        let file = try XCTUnwrap(try FileManager.default.contentsOfDirectory(at: export, includingPropertiesForKeys: nil)
            .first { $0.pathExtension == "pdf" })
        let page = try XCTUnwrap(PDFDocument(url: file)?.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertGreaterThan(page.width, page.height, "landscape")
        XCTAssertTrue((PDFDocument(url: file)?.string ?? "").contains("Arbeitszeitnachweis"))
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? FileManager.default.copyItem(at: file, to: URL(fileURLWithPath: dir).appendingPathComponent("export-month.pdf"))
        }
    }
}
