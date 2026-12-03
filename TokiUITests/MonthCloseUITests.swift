import PDFKit
import XCTest

/// Documentation mode, monthly close: last month's statement is created as PDF (also archived in
/// the backup folder), marked as sent, and a later edit of that month leads to version 2 with one
/// correction. Without a usable backup folder the statement stays in the app with a warning.
final class MonthCloseUITests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() {
        folders.forEach { try? FileManager.default.removeItem(at: $0) }
        super.tearDown()
    }

    func testCloseMonth() throws {
        let export = try folder("export"), backup = try folder("backup")
        let app = launch(["TOKI_EXPORT_DIR": export.path, "TOKI_BACKUP_FOLDER": backup.path])
        // Due on the 5th (neutral reminder day): after that, last month is overdue (owner decision D2).
        app.tab("Export").tap()
        let listRow = app.buttons["close-\(Self.lastMonthKey)"]
        XCTAssertTrue(listRow.waitForExistence(timeout: 5))
        let pastDue = Calendar(identifier: .gregorian).component(.day, from: Date()) > 5
        XCTAssertTrue(listRow.label.contains(pastDue ? "überfällig seit" : "fällig bis"), listRow.label)
        openClose(app)

        app.keepStatement()
        let pdf = export.appendingPathComponent("Toki-Nachweis-\(Self.lastMonthKey)-v1.pdf")
        XCTAssertTrue(waitForFile(pdf), "statement PDF exported")
        let size = (try? FileManager.default.attributesOfItem(atPath: pdf.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(size, 0)
        let text = try XCTUnwrap(PDFDocument(url: pdf)?.string)
        for day in Self.weekdaysOfLastMonth() {
            XCTAssertTrue(text.contains(day), "\(day) in the PDF text")
        }
        XCTAssertTrue(text.contains("Arbeitszeitnachweis"))
        XCTAssertTrue(text.contains("Monatsübersicht"))
        XCTAssertTrue(text.contains("Aufbewahrung"), "retention named in the footer")
        XCTAssertTrue(reveal(app.buttons["shareStatement"], in: app), "PDF share button under the steps")
        let archived = backup.appendingPathComponent("Nachweise/Toki-Nachweis-\(Self.lastMonthKey)-v1.pdf")
        XCTAssertTrue(waitForFile(archived), "statement archived in the backup folder")
        XCTAssertEqual(app.staticTexts["statementVersion"].label, "Version 1")
        XCTAssertFalse(app.staticTexts["archiveWarning"].exists)
        XCTAssertTrue(reveal(app.staticTexts["noChanges"], in: app), "no tappable-looking button without changes")
        XCTAssertFalse(app.buttons["createStatement"].exists)
        keep(pdf, app: app, name: "month-close-v1")

        XCTAssertTrue(reveal(app.buttons["markSent"], in: app))
        app.buttons["markSent"].tap()
        let sent = app.staticTexts["sentDate"]
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        XCTAssertEqual(sent.label, Self.dayMonth(Date()))
        XCTAssertFalse(app.staticTexts["closeOverdue"].exists, "sent: no longer overdue")

        // Change a day of the closed month afterwards: a weekday in its middle gets a vacation day.
        app.tab("Monat").tap()
        let previous = app.buttons["Vorheriger Monat"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        open(day: Self.midMonthWeekday(), in: app)
        // The editor says the month was already sent; saving stays possible.
        let notice = app.staticTexts["sentMonthNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "notice about the sent month")
        XCTAssertTrue(notice.label.contains("am \(Self.dayMonth(Date())) gesendet"), notice.label)
        XCTAssertTrue(app.chooseDayType("vacation"), "vacation under „Andere Tagesart“")
        XCTAssertFalse(app.buttons["Sichern"].waitForExistence(timeout: 2), "quick booking closes the editor")

        app.tab("Export").tap()
        let changed = app.staticTexts["changedSince"]
        XCTAssertTrue(reveal(changed, in: app), "close screen notices the edit")
        let create = app.buttons["createStatement"]
        XCTAssertTrue(reveal(create, in: app))
        XCTAssertTrue(create.isEnabled)
        create.tap()
        app.confirmKeepDialog()
        let version = app.staticTexts["statementVersion"]
        XCTAssertTrue(reveal(version, in: app))
        XCTAssertTrue(waitFor { version.label == "Version 2" }, version.label)
        // The corrections sit in the folded history; the PDF shows none of them.
        let history = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verlauf'")).firstMatch
        XCTAssertTrue(reveal(history, in: app), "history of versions")
        history.tap()
        // The folded list renders its rows lazily: scroll until the one correction (by its text) is there.
        let correction = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'fehlt → Urlaub'")).firstMatch
        XCTAssertTrue(reveal(correction, in: app), "corrections against version 1 in the history")
        XCTAssertTrue(waitForFile(export.appendingPathComponent("Toki-Nachweis-\(Self.lastMonthKey)-v2.pdf")))
        keep(export.appendingPathComponent("Toki-Nachweis-\(Self.lastMonthKey)-v2.pdf"), app: app, name: "month-close-v2")
    }

    func testArchiveWarnings() throws {
        // No backup folder: the statement stays in the app, a warning says it is not archived.
        var app = launch([:])
        openClose(app)
        app.keepStatement()
        XCTAssertTrue(app.staticTexts["statementVersion"].waitForExistence(timeout: 5))
        let warning = app.staticTexts["archiveWarning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.hasPrefix("Nicht im Sicherungsordner abgelegt"), warning.label)
        app.terminate()

        // The archive folder cannot be created (a file is in its way): warning, nothing lost.
        let backup = try folder("blocked")
        try Data("x".utf8).write(to: backup.appendingPathComponent("Nachweise"))
        app = launch(["TOKI_BACKUP_FOLDER": backup.path])
        openClose(app)
        app.keepStatement()
        XCTAssertTrue(app.staticTexts["statementVersion"].waitForExistence(timeout: 5))
        let failed = app.staticTexts["archiveWarning"]
        XCTAssertTrue(failed.waitForExistence(timeout: 10))
        XCTAssertTrue(failed.label.hasPrefix("Nicht im Sicherungsordner abgelegt"), failed.label)
        app.terminate()

        // A different file already has the name (another device's version 1): it stays, the new
        // statement goes next to it under a name with its creation time.
        let shared = try folder("taken")
        let archive = shared.appendingPathComponent("Nachweise")
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        let taken = archive.appendingPathComponent("Toki-Nachweis-\(Self.lastMonthKey)-v1.pdf")
        try Data("other device".utf8).write(to: taken)
        app = launch(["TOKI_BACKUP_FOLDER": shared.path])
        openClose(app)
        app.keepStatement()
        XCTAssertTrue(app.staticTexts["statementVersion"].waitForExistence(timeout: 5))
        let prefix = "Toki-Nachweis-\(Self.lastMonthKey)-v1-"
        let unique = waitFor(timeout: 15) {
            ((try? FileManager.default.contentsOfDirectory(atPath: archive.path)) ?? []).contains { $0.hasPrefix(prefix) }
        }
        XCTAssertTrue(unique, "statement archived under a unique name")
        XCTAssertEqual(try Data(contentsOf: taken), Data("other device".utf8), "existing file not overwritten")
        XCTAssertFalse(app.staticTexts["archiveWarning"].exists)
    }

    // MARK: Steps

    /// An unconfirmed location entry warns only at the month close, where one tap confirms the
    /// month; the PDF can be looked at before and after creating it.
    func testConfirmAutomaticEntriesAndViewThePDF() throws {
        let app = launch(["TOKI_AUTOMATIC_DEMO": "1"])
        XCTAssertTrue(app.tab("Monat").waitForExistence(timeout: 5))
        app.tab("Monat").tap()
        let previous = app.buttons["Vorheriger Monat"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        let badge = app.descendants(matching: .any)["dayBadge-\(Self.firstDemoDay)"]
        XCTAssertTrue(app.dayRow("\(Self.firstDemoDay)").waitForExistence(timeout: 5))
        XCTAssertFalse(badge.exists, "no warning on the day itself")

        app.tab("Export").tap()
        let row = app.buttons["close-\(Self.lastMonthKey)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let pending = app.staticTexts["pendingAutomatic"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertTrue(pending.label.hasSuffix(": 1"), pending.label)
        XCTAssertTrue(reveal(app.buttons["previewStatement"], in: app))
        app.buttons["previewStatement"].tap()
        XCTAssertTrue(closePreview(app), "draft PDF shown in Quick Look")

        XCTAssertTrue(reveal(app.buttons["confirmAllAutomatic"], in: app))
        app.buttons["confirmAllAutomatic"].tap()
        XCTAssertTrue(pending.waitForNonExistence(timeout: 5), "nothing left to confirm")

        XCTAssertTrue(reveal(app.buttons["createStatement"], in: app))
        app.keepStatement()
        let view = app.buttons["viewStatement"]
        XCTAssertTrue(reveal(view, in: app))
        view.tap()
        XCTAssertTrue(closePreview(app), "created PDF shown in Quick Look")
    }

    /// Waits for the Quick Look sheet and closes it.
    private func closePreview(_ app: XCUIApplication) -> Bool {
        let done = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"]
        guard done.waitForExistence(timeout: 10) else { return false }
        done.tap()
        return done.waitForNonExistence(timeout: 5)
    }

    /// First Monday to Friday of last month that is not a public holiday in Bavaria's fixed list.
    private static var firstDemoDay: String {
        let calendar = Calendar.current
        var day = lastMonthStart
        let fixed = ["01-01", "01-06", "05-01", "08-15", "10-03", "11-01", "12-25", "12-26"]
        let format = DateFormatter()
        format.dateFormat = "MM-dd"
        while !(2...6).contains(calendar.component(.weekday, from: day)) || fixed.contains(format.string(from: day)) {
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return iso(day)
    }

    private func launch(_ environment: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = environment.merging(["TOKI_COMPLIANCE_DEMO": "1"]) { first, _ in first }
        app.launch()
        return app
    }

    /// A kept version can be taken back until it is sent; then the month is open again and the next one is version 1.
    func testWithdrawBeforeSendingButNotAfter() throws {
        let backup = try folder("backup")
        let app = launch(["TOKI_BACKUP_FOLDER": backup.path])
        openClose(app)
        // Before keeping: preview first, no stored version.
        XCTAssertTrue(app.buttons["previewStatement"].exists)
        XCTAssertFalse(app.staticTexts["statementVersion"].exists)
        app.keepStatement()
        XCTAssertTrue(app.staticTexts["statementVersion"].waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(app.buttons["withdrawStatement"], in: app), "a version not yet sent can be taken back")
        app.buttons["withdrawStatement"].tap()
        let confirm = app.buttons.matching(identifier: "confirmWithdraw").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["createStatement"].waitForExistence(timeout: 5), "the month is open again")
        XCTAssertFalse(app.staticTexts["statementVersion"].exists)

        // Kept again, sent: no more withdrawing.
        app.keepStatement()
        XCTAssertEqual(app.staticTexts["statementVersion"].label, "Version 1", "the freed version number is used again")
        XCTAssertTrue(reveal(app.buttons["markSent"], in: app))
        app.buttons["markSent"].tap()
        XCTAssertTrue(app.staticTexts["sentDate"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["withdrawStatement"].exists, "a sent version stays")
    }

    private func openClose(_ app: XCUIApplication) {
        app.tab("Export").tap()
        let row = app.buttons["close-\(Self.lastMonthKey)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Monatsabschluss entry of last month")
        row.tap()
        XCTAssertTrue(app.buttons["createStatement"].waitForExistence(timeout: 5))
    }

    private func open(day: Date, in app: XCUIApplication) {
        let toast = app.descendants(matching: .any)["toast"]
        if toast.exists { _ = toast.waitForNonExistence(timeout: 6) }
        let row = app.dayRow("\(Self.iso(day))")
        var tries = 0
        func placed() -> Bool { row.exists && row.isHittable && (280...620).contains(row.frame.midY) }
        // Short drags near the row: a swipe overshoots the window between the stamping card and the
        // month card.
        func drag(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
        }
        while !placed() && tries < 30 {
            // The list keeps its offset when the month changes: towards the top first, then down.
            if row.exists {
                if row.frame.midY < 280 { drag(0.45, 0.6) } else { drag(0.6, 0.45) }
            } else if tries < 10 {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
            tries += 1
        }
        XCTAssertTrue(placed(), "day row \(row.identifier) on screen")
        row.tap()
        XCTAssertTrue(app.buttons["Sichern"].waitForExistence(timeout: 5), "editor of \(row.identifier) opened")
    }

    /// Scrolls down, then back up, until `element` is on screen.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 3) && element.isHittable { return true }
        for index in 0..<16 {
            if index < 8 { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
            if element.exists && element.isHittable { return true }
        }
        return false
    }

    private func folder(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("toki-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folders.append(url)
        return url
    }

    private func waitForFile(_ url: URL, timeout: TimeInterval = 15) -> Bool {
        waitFor(timeout: timeout) { FileManager.default.fileExists(atPath: url.path) }
    }

    private func waitFor(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { usleep(250_000) }
        return condition()
    }

    /// With SCREENSHOT_DIR set: the PDF and a screenshot of the close screen for a visual check.
    private func keep(_ pdf: URL, app: XCUIApplication, name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let target = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target.appendingPathComponent(name + ".pdf"))
        try? FileManager.default.copyItem(at: pdf, to: target.appendingPathComponent(name + ".pdf"))
        try? app.screenshot().pngRepresentation.write(to: target.appendingPathComponent(name + ".png"))
    }

    // MARK: Dates

    private static var lastMonthStart: Date {
        let calendar = Calendar.current
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        return calendar.date(byAdding: .month, value: -1, to: thisMonth)!
    }

    private static var lastMonthKey: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: lastMonthStart)
    }

    /// Every Monday to Friday of last month as "dd.MM.": each has a target or is a holiday, so
    /// each is a row of the statement.
    private static func weekdaysOfLastMonth() -> [String] {
        let calendar = Calendar.current
        let range = calendar.range(of: .day, in: .month, for: lastMonthStart)!
        return range.compactMap { offset in
            let day = calendar.date(byAdding: .day, value: offset - 1, to: lastMonthStart)!
            return (2...6).contains(calendar.component(.weekday, from: day)) ? dayMonth(day) : nil
        }
    }

    /// The first Monday to Friday from the 15th on (the demo books only the first workdays).
    private static func midMonthWeekday() -> Date {
        let calendar = Calendar.current
        var day = calendar.date(byAdding: .day, value: 14, to: lastMonthStart)!
        while !(2...6).contains(calendar.component(.weekday, from: day)) {
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return day
    }

    private static func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "dd.MM."
        return formatter.string(from: date)
    }
}
