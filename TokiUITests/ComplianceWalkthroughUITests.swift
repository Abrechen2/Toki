import XCTest

/// Exploratory walkthrough of the documentation mode (ArbZG) against a real backup file.
/// Opt-in: runs only with TOKI_WALKTHROUGH=1 and TOKI_SNAPSHOT naming a backup on the host; the
/// file never enters the repository. Screenshots and a value log (walkthrough.txt) go to
/// SCREENSHOT_DIR, statement files to TOKI_EXPORT_DIR. The dates below fit a backup that ends in
/// October 2026; override them with TOKI_WALKTHROUGH_* variables for another backup.
///
/// It asserts only what must clearly hold and keeps going after a failed step: the screenshots
/// are the result and are judged by a person.
final class ComplianceWalkthroughUITests: XCTestCase {
    private var snapshotPath = ""
    private let env = ProcessInfo.processInfo.environment

    private var modeFrom: String { env["TOKI_WALKTHROUGH_FROM"] ?? "2026-09-01" }
    /// Past weekdays without entries in the closed month.
    private var longDay: String { env["TOKI_WALKTHROUGH_LONG_DAY"] ?? "2026-09-23" }
    private var travelDay: String { env["TOKI_WALKTHROUGH_TRAVEL_DAY"] ?? "2026-09-24" }
    /// A Sunday and the Friday after it.
    private var sunday: String { env["TOKI_WALKTHROUGH_SUNDAY"] ?? "2026-09-20" }
    private var restDay: String { env["TOKI_WALKTHROUGH_REST_DAY"] ?? "2026-09-25" }
    /// Empty weekday of the closed month that is changed after the statement.
    private var changedDay: String { env["TOKI_WALKTHROUGH_CHANGED_DAY"] ?? "2026-09-29" }
    private var closedMonth: String { String(modeFrom.prefix(7)) }

    override func setUpWithError() throws {
        try XCTSkipUnless(env["TOKI_WALKTHROUGH"] == "1", "opt-in: TOKI_WALKTHROUGH=1")
        snapshotPath = env["TOKI_SNAPSHOT"] ?? ""
        try XCTSkipIf(snapshotPath.isEmpty, "needs TOKI_SNAPSHOT")
        continueAfterFailure = true
    }

    // MARK: 1 Baseline

    func test01Baseline() {
        var app = launch(mode: false)
        shot(app, "01-baseline-october")
        note("baseline account=\(tile(app, "Überstundenkonto")) vacation=\(tile(app, "Resturlaub heute"))")
        showMonth(app, back: 1)
        shot(app, "01-baseline-september")
        note("baseline september monthOvertime=\(tile(app, "Überstunden Monat")) actual=\(tile(app, "Ist Monat"))")
        app.terminate()

        app = launch(mode: true)
        shot(app, "01-mode-october")
        // With the mode on the card shows Zeitkonto and the 24-week average (vacation stays in its tab).
        note("mode account=\(tile(app, "Zeitkonto")) average=\(label(app.descendants(matching: .any)["average24Weeks"])) title=\(label(app.staticTexts["monthTitle"]))")
        XCTAssertTrue(app.staticTexts["monthTitle"].exists, "month title next to the ArbZG badge")
        showMonth(app, back: 1)
        shot(app, "01-mode-september")
        note("mode september monthOvertime=\(tile(app, "Überstunden Monat")) actual=\(tile(app, "Ist Monat"))")
    }

    // MARK: 2 Settings

    func test02Settings() {
        let app = launch(mode: true)
        app.tabBars.buttons["Mehr"].tap()
        shot(app, "02-more")
        guard tap(app.buttons["editJob"]) else { return }
        let toggle = app.switches["complianceToggle"]
        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "1", "mode is on")
        shot(app, "02-job-compliance-section")
        app.swipeUp()
        shot(app, "02-job-compliance-section-2")

        reveal(app.buttons["complianceRules"], in: app)
        if tap(app.buttons["complianceRules"]) {
            shot(app, "02-rules-top")
            let weekend = app.switches["weekendMinimum"]
            if weekend.waitForExistence(timeout: 5) {
                flip(weekend, in: app)
                let stepper = app.steppers["weekendMinimumValue"]
                if stepper.waitForExistence(timeout: 5) { stepper.buttons.element(boundBy: 1).tap() }
                XCTAssertTrue(shows(app, "8:15"), "weekend minimum 8:15")
            }
            shot(app, "02-rules-weekend-815")
            let autoBreak = app.switches["autoBreak"]
            reveal(autoBreak, in: app)
            note("autoBreak switch=\(autoBreak.exists ? String(describing: autoBreak.value) : "missing")")
            if autoBreak.exists, autoBreak.value as? String != "1" { flip(autoBreak, in: app) }
            shot(app, "02-rules-auto-break")
            for index in 1...4 {
                app.swipeUp()
                shot(app, "02-rules-scroll-\(index)")
            }
            back(app)
        }

        reveal(app.buttons["scheduleChanges"], in: app)
        if tap(app.buttons["scheduleChanges"]) {
            shot(app, "02-schedule-changes-empty")
            if tap(app.buttons["addScheduleChange"]) {
                shot(app, "02-schedule-change-new")
                setDate(app, "scheduleChangeFrom", monthsForward: 2, dayLabel: "1. Januar")
                shot(app, "02-schedule-change-date")
                // Monday to Thursday one step (15 min) down: 4 x 8:30 + 5:00 = 39 h -> 38 h.
                for weekday in 2...5 {
                    let stepper = app.steppers["target-\(weekday)"]
                    reveal(stepper, in: app)
                    if stepper.exists { stepper.buttons.element(boundBy: 0).tap() }
                }
                shot(app, "02-schedule-change-38h")
                back(app)
                shot(app, "02-schedule-changes-list")
                // Read from the change list: "Soll pro Woche" is scrolled away in the editor.
                note("schedule change weekly=\(shows(app, "38:00") ? "38:00" : "not 38:00")")
            }
            back(app)
        }
        shot(app, "02-job-after-changes")
        if tap(app.buttons["saveSettings"], timeout: 2) { sleep(1) }
        shot(app, "02-after-save")
    }

    // MARK: 3 Month view

    func test03MonthView() {
        let app = launch(mode: true)
        shot(app, "03-october-top")
        XCTAssertTrue(app.buttons["stampIn"].waitForExistence(timeout: 5), "stamp card on today")
        collectBadges(app, label: "october")
        shot(app, "03-october-bottom")
        showMonth(app, back: 1)
        scrollToTop(app)
        shot(app, "03-september-top")
        collectBadges(app, label: "september")
        shot(app, "03-september-bottom")
        // An imported day with findings.
        open(day: "\(closedMonth)-08", in: app)
        shot(app, "03-september-08-editor")
        app.swipeUp()
        shot(app, "03-september-08-editor-2")
        note("09-08 legal=\(label(app.staticTexts["dayLegalWork"])) credit=\(label(app.staticTexts["dayCredit"]))")
        tap(app.buttons["Abbrechen"])
    }

    // MARK: 4 Stamping

    func test04Stamping() {
        let app = launch(mode: true)
        guard tap(app.buttons["stampIn"], timeout: 10) else { return }
        shot(app, "04-stamp-running")
        sleep(65)
        switchActivity(app, to: "Reise passiv")
        shot(app, "04-stamp-travel")
        sleep(65)
        switchActivity(app, to: "Geschäftsessen")
        shot(app, "04-stamp-meal")
        sleep(65)
        tap(app.buttons["stampOut"])
        XCTAssertTrue(app.buttons["stampIn"].waitForExistence(timeout: 5), "stamped out")
        shot(app, "04-stamp-out-month")
        open(day: iso(Date()), in: app)
        shot(app, "04-today-editor")
        note("today legal=\(label(app.staticTexts["dayLegalWork"])) credit=\(label(app.staticTexts["dayCredit"])) delta=\(label(app.staticTexts["dayDelta"]))")
        app.swipeUp()
        shot(app, "04-today-editor-2")
        tap(app.buttons["Abbrechen"])
    }

    // MARK: 5-8 Documented days and the monthly close

    func test05DocumentedDaysAndClose() {
        let app = launch(mode: true)
        showMonth(app, back: 1)
        longDayScenario(app)
        travelDayScenario(app)
        sundayScenario(app)
        scrollToTop(app)
        shot(app, "07-september-after-edits")
        collectBadges(app, label: "september-after-edits")
        monthCloseScenario(app)
    }

    private func longDayScenario(_ app: XCUIApplication) {
        open(day: longDay, in: app)
        shot(app, "05-long-day-empty")
        addBlock(app, kind: nil, start: (7, 0), startZone: nil, end: (19, 30), endZone: nil)
        let card = app.descendants(matching: .any)["findingsCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "findings card on a 12:30 day")
        scrollSheetToTop(app)
        shot(app, "05-long-day-findings")
        note("long day legal=\(label(app.staticTexts["dayLegalWork"])) credit=\(label(app.staticTexts["dayCredit"]))")
        if tap(app.buttons["notTravel"]) {
            let reason = app.textFields["violationReason"]
            if reason.waitForExistence(timeout: 5) {
                reveal(reason, in: app)
                reason.tap()
                reason.typeText("Abnahme beim Kunden\n")
            }
            flip(app.switches["emergency14"], in: app)
            flip(app.switches["employerInformed"], in: app)
            shot(app, "05-long-day-reason")
            app.swipeUp()
            shot(app, "05-long-day-reason-2")
        }
        save(app)
        shot(app, "05-long-day-month")
        let badge = app.descendants(matching: .any)["dayBadge-\(longDay)"]
        note("long day badge=\(badge.waitForExistence(timeout: 5) ? badge.label : "none") late=\(label(app.descendants(matching: .any)["dayLate-\(longDay)"]))")
        XCTAssertEqual(badge.label, "über 10 h")
    }

    private func travelDayScenario(_ app: XCUIApplication) {
        open(day: travelDay, in: app)
        addBlock(app, kind: nil, start: (8, 0), startZone: "Asia/Dubai", end: (12, 0), endZone: nil)
        addBlock(app, kind: "Reise passiv", start: (12, 0), startZone: "Asia/Dubai", end: (19, 30),
                 endZone: "Europe/Berlin")
        addBlock(app, kind: nil, start: (19, 45), startZone: nil, end: (21, 0), endZone: nil)
        scrollSheetToTop(app)
        shot(app, "06-travel-day")
        let legal = label(app.staticTexts["dayLegalWork"]), credit = label(app.staticTexts["dayCredit"])
        note("travel day legal=\(legal) credit=\(credit)")
        XCTAssertEqual(legal, "5:15")
        XCTAssertEqual(credit, "14:45")
        app.swipeUp()
        shot(app, "06-travel-day-2")
        app.swipeUp()
        shot(app, "06-travel-day-3")
        save(app)
        shot(app, "06-travel-day-month")
    }

    private func sundayScenario(_ app: XCUIApplication) {
        open(day: sunday, in: app)
        addBlock(app, kind: nil, start: (8, 0), startZone: nil, end: (9, 15), endZone: nil)
        scrollSheetToTop(app)
        shot(app, "07-sunday-findings")
        let basis = app.textFields["workBasis"]
        reveal(basis, in: app)
        if basis.exists {
            basis.tap()
            basis.typeText("Montage im Ausland, § 10\n")
        } else {
            note("sunday: no workBasis field")
        }
        shot(app, "07-sunday-basis")
        note("sunday legal=\(label(app.staticTexts["dayLegalWork"])) credit=\(label(app.staticTexts["dayCredit"])) delta=\(label(app.staticTexts["dayDelta"]))")
        save(app)
        shot(app, "07-sunday-month")

        open(day: restDay, in: app)
        shot(app, "07-rest-day-editor")
        guard app.chooseDayType("replacementRest") else { return }
        let obligation = app.buttons["obligation-\(sunday)"]
        XCTAssertTrue(obligation.waitForExistence(timeout: 5), "obligation for the Sunday")
        shot(app, "07-rest-sheet")
        note("obligation=\(label(obligation)) freeSundays=\(label(app.staticTexts["freeSundays"]))")
        if obligation.exists { obligation.tap() }
        shot(app, "07-rest-preview")
        note("preview debit=\(label(app.staticTexts["restPreviewDebit"])) remaining=\(label(app.staticTexts["restPreviewRemaining"])) free=\(label(app.staticTexts["restPreviewFree"]))")
        tap(app.buttons["restBook"])
        sleep(1)
        open(day: restDay, in: app)
        shot(app, "07-rest-day-booked")
        note("rest day delta=\(label(app.staticTexts["dayDelta"]))")
        tap(app.buttons["Abbrechen"])
    }

    private func monthCloseScenario(_ app: XCUIApplication) {
        app.tabBars.buttons["Export"].tap()
        shot(app, "08-export")
        guard tap(app.buttons["close-\(closedMonth)"], timeout: 5) else { return }
        shot(app, "08-close-before")
        reveal(app.buttons["createStatement"], in: app)
        shot(app, "08-close-before-2")
        guard tap(app.buttons["createStatement"]) else { return }
        if let dir = env["TOKI_EXPORT_DIR"] {
            let pdf = URL(fileURLWithPath: dir).appendingPathComponent("Toki-Nachweis-\(closedMonth)-v1.pdf")
            XCTAssertTrue(waitFor { FileManager.default.fileExists(atPath: pdf.path) }, "PDF v1 exported")
        }
        shot(app, "08-close-v1")
        // The warning sits above the steps; scroll back up before reading it.
        scrollToTop(app)
        note("statement=\(label(app.staticTexts["statementVersion"])) archive=\(label(app.staticTexts["archiveWarning"]))")
        app.swipeUp()
        shot(app, "08-close-v1-2")
        reveal(app.buttons["markSent"], in: app)
        if tap(app.buttons["markSent"]) {
            shot(app, "08-close-sent")
            note("sent=\(label(app.staticTexts["sentDate"]))")
        }

        // Change a day of the closed month afterwards.
        app.tabBars.buttons["Monat"].tap()
        showMonth(app, back: 1)
        open(day: changedDay, in: app)
        shot(app, "08-changed-day-editor")
        if app.chooseDayType("vacation") { sleep(1) } else { tap(app.buttons["Abbrechen"]) }
        shot(app, "08-changed-day-month")

        app.tabBars.buttons["Export"].tap()
        sleep(1)
        shot(app, "08-close-after-change")
        let changed = app.staticTexts["changedSince"]
        note("changedSince=\(changed.waitForExistence(timeout: 3) ? changed.label : "missing") invalidated=\(label(app.descendants(matching: .any)["invalidated"]))")
        reveal(app.buttons["createStatement"], in: app)
        guard tap(app.buttons["createStatement"]) else { return }
        sleep(2)
        shot(app, "08-close-v2")
        note("statement=\(label(app.staticTexts["statementVersion"]))")
        let corrections = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'correction-'"))
        reveal(corrections.firstMatch, in: app)
        note("corrections=\(corrections.count) first=\(corrections.count > 0 ? corrections.firstMatch.label : "-")")
        shot(app, "08-close-v2-corrections")
        app.swipeUp()
        shot(app, "08-close-v2-bottom")
    }

    // MARK: 9 Other tabs

    func test09Tabs() {
        let app = launch(mode: true)
        for (index, tab) in ["Übersicht", "Urlaub", "Export", "Mehr"].enumerated() {
            app.tabBars.buttons[tab].tap()
            sleep(2)
            shot(app, "09-tab-\(index)-top")
            app.swipeUp()
            shot(app, "09-tab-\(index)-scrolled")
            app.swipeUp()
            shot(app, "09-tab-\(index)-scrolled-2")
        }
    }

    // MARK: 10 Mode off

    func test10ModeOff() {
        let app = launch(mode: true)
        // Some documented days first, so switching off has something to change.
        showMonth(app, back: 1)
        open(day: longDay, in: app)
        addBlock(app, kind: nil, start: (7, 0), startZone: nil, end: (19, 30), endZone: nil)
        save(app)
        showMonth(app, back: 0)
        note("before off account=\(tile(app, "Zeitkonto")) average=\(label(app.descendants(matching: .any)["average24Weeks"]))")

        app.tabBars.buttons["Mehr"].tap()
        guard tap(app.buttons["editJob"]) else { return }
        let toggle = app.switches["complianceToggle"]
        reveal(toggle, in: app)
        flip(toggle, in: app)
        sleep(1)
        shot(app, "10-toggle-off")
        XCTAssertEqual(toggle.value as? String, "0", "mode switched off")
        app.swipeUp()
        shot(app, "10-toggle-off-2")
        if !tap(app.buttons["saveSettings"], timeout: 2) { back(app) }
        sleep(1)

        app.tabBars.buttons["Monat"].tap()
        showMonth(app, back: 0)
        sleep(2)
        shot(app, "10-off-october")
        XCTAssertFalse(app.buttons["stampIn"].exists, "stamp card gone")
        note("off account=\(tile(app, "Überstundenkonto")) vacation=\(tile(app, "Resturlaub heute"))")
        collectBadges(app, label: "off-october")
        showMonth(app, back: 1)
        scrollToTop(app)
        shot(app, "10-off-september")
        note("off september monthOvertime=\(tile(app, "Überstunden Monat")) actual=\(tile(app, "Ist Monat"))")
        collectBadges(app, label: "off-september")
        open(day: longDay, in: app)
        shot(app, "10-off-long-day-editor")
        tap(app.buttons["Abbrechen"])
    }

    // MARK: Steps

    private func launch(mode: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        var environment = ["TOKI_SNAPSHOT": snapshotPath]
        if mode {
            environment["TOKI_COMPLIANCE"] = "1"
            environment["TOKI_COMPLIANCE_FROM"] = modeFrom
        }
        if let dir = env["TOKI_EXPORT_DIR"] { environment["TOKI_EXPORT_DIR"] = dir }
        app.launchEnvironment = environment
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Monat"].waitForExistence(timeout: 20))
        sleep(2)
        return app
    }

    /// Current month, then `back` months earlier.
    private func showMonth(_ app: XCUIApplication, back: Int) {
        app.tabBars.buttons["Monat"].tap()
        tap(app.buttons["Heute"], timeout: 3)
        for _ in 0..<back { tap(app.buttons["Vorheriger Monat"], timeout: 3) }
        sleep(2)
    }

    /// A tap on the status bar scrolls the editor up without pulling the sheet down.
    private func scrollSheetToTop(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        sleep(1)
    }

    private func scrollToTop(_ app: XCUIApplication) {
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
    }

    private func open(day: String, in app: XCUIApplication) {
        let toast = app.descendants(matching: .any)["toast"]
        if toast.exists { _ = toast.waitForNonExistence(timeout: 6) }
        let row = app.buttons["day-\(day)"]
        var tries = 0
        func placed() -> Bool { row.exists && row.isHittable && (280...600).contains(row.frame.midY) }
        // Short drags: a fast swipe overshoots the window between the stamp card and the month card.
        func drag(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
        }
        while !placed() && tries < 30 {
            if row.exists {
                if row.frame.midY < 280 { drag(0.45, 0.6) } else { drag(0.6, 0.45) }
            } else if tries < 10 {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
            tries += 1
        }
        XCTAssertTrue(placed(), "day row \(day) on screen")
        row.tap()
        XCTAssertTrue(app.buttons["Sichern"].waitForExistence(timeout: 5), "editor of \(day) opened")
    }

    private func save(_ app: XCUIApplication) {
        tap(app.navigationBars.buttons["Sichern"], timeout: 3)
        sleep(1)
    }

    private func addBlock(_ app: XCUIApplication, kind: String?, start: (Int, Int), startZone: String?,
                          end: (Int, Int), endZone: String?) {
        let add = app.buttons["addBlock"]
        reveal(add, in: app)
        guard tap(add) else { return }
        guard app.buttons["blockSave"].waitForExistence(timeout: 5) else { return }
        if let kind, tap(app.buttons["blockKind"]) { tap(app.buttons[kind].firstMatch) }
        if let startZone { chooseZone(app, "blockStartZone", startZone) }
        setTime(app, "blockStart", start)
        if let endZone { chooseZone(app, "blockEndZone", endZone) }
        setTime(app, "blockEnd", end)
        // The editor scrolls; the add button may be off screen afterwards, so wait for the sheet to close.
        if !tap(app.buttons["blockSave"]) || !app.buttons["blockSave"].waitForNonExistence(timeout: 5) {
            shot(app, "xx-block-not-saved-\(start.0)")
            note("block \(start)–\(end) not saved")
            tap(app.buttons["Abbrechen"].firstMatch, timeout: 1)
        }
    }

    private func chooseZone(_ app: XCUIApplication, _ id: String, _ zone: String) {
        let button = app.buttons[id]
        reveal(button, in: app)
        guard tap(button) else { return }
        let search = app.searchFields.firstMatch
        guard search.waitForExistence(timeout: 5) else { return }
        search.tap()
        search.typeText(String(zone.split(separator: "/").last!))
        tap(app.buttons["zone-\(zone)"])
        _ = app.buttons["blockSave"].waitForExistence(timeout: 5)
    }

    /// Compact time picker: the tap opens hour and minute wheels in a popover.
    private func setTime(_ app: XCUIApplication, _ id: String, _ time: (Int, Int)) {
        let picker = app.datePickers[id]
        reveal(picker, in: app)
        guard tap(picker) else { return }
        let hour = app.pickerWheels.element(boundBy: 0)
        guard hour.waitForExistence(timeout: 5) else { return }
        hour.adjust(toPickerWheelValue: String(format: "%02d", time.0))
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", time.1))
        tap(app.buttons["PopoverDismissRegion"])
    }

    /// Compact date picker: the tap opens a calendar; page forward and pick the day.
    private func setDate(_ app: XCUIApplication, _ id: String, monthsForward: Int, dayLabel: String) {
        let picker = app.datePickers[id]
        reveal(picker, in: app)
        guard tap(picker) else { return }
        sleep(1)
        shot(app, "02-date-picker-open")
        for _ in 0..<monthsForward { tap(app.buttons["Nächster Monat"].firstMatch, timeout: 3) }
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", dayLabel)).firstMatch
        if !tap(day, timeout: 3) { note("date picker: \(dayLabel) not found") }
        tap(app.buttons["PopoverDismissRegion"], timeout: 3)
    }

    private func switchActivity(_ app: XCUIApplication, to kind: String) {
        guard tap(app.buttons["stampActivity"]) else { return }
        tap(app.buttons[kind].firstMatch)
        sleep(1)
        note("activity now=\(label(app.buttons["stampActivity"]))")
    }

    // MARK: Helpers

    @discardableResult
    private func tap(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        guard element.waitForExistence(timeout: timeout), element.isHittable else {
            note("not tappable: \(element)")
            return false
        }
        element.tap()
        return true
    }

    private func back(_ app: XCUIApplication) {
        tap(app.navigationBars.buttons.element(boundBy: 0), timeout: 3)
        sleep(1)
    }

    private func flip(_ toggle: XCUIElement, in app: XCUIApplication) {
        reveal(toggle, in: app)
        guard toggle.exists else { return note("switch missing: \(toggle)") }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    /// Lazy lists: scroll down, then back up, until the element is on screen and clear of the
    /// navigation bar (a row under the bar counts as hittable, but the tap hits the bar).
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        func clear() -> Bool { element.exists && element.isHittable && element.frame.minY > 140 }
        if clear() { return }
        for index in 0..<14 {
            if element.exists && element.isHittable && element.frame.minY <= 140 {
                let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                middle.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
            } else if index < 7 {
                app.swipeUp(velocity: .slow)
            } else {
                app.swipeDown(velocity: .slow)
            }
            if clear() { return }
        }
    }

    private func label(_ element: XCUIElement) -> String {
        element.waitForExistence(timeout: 2) ? element.label : "-"
    }

    private func shows(_ app: XCUIApplication, _ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
            .firstMatch.waitForExistence(timeout: 3)
    }

    /// Value of a month-card tile: the text right below its title.
    private func tile(_ app: XCUIApplication, _ title: String) -> String {
        let header = app.staticTexts[title].firstMatch
        guard header.waitForExistence(timeout: 5) else { return "?" }
        let frame = header.frame
        let candidates = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", ".*[0-9].*"))
        for index in 0..<min(candidates.count, 120) {
            let text = candidates.element(boundBy: index)
            let other = text.frame
            if other.minY >= frame.maxY - 2 && other.minY < frame.maxY + 30 && abs(other.minX - frame.minX) < 10 {
                return text.label
            }
        }
        return "?"
    }

    /// Logs every finding badge of the month while scrolling through it.
    private func collectBadges(_ app: XCUIApplication, label: String) {
        var seen: [String: String] = [:]
        let badges = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'dayBadge-' OR identifier BEGINSWITH 'dayLate-'"))
        for pass in 0..<6 {
            for index in 0..<badges.count {
                let badge = badges.element(boundBy: index)
                seen[badge.identifier] = badge.label
            }
            if pass < 5 { app.swipeUp() }
        }
        note("badges \(label): " + seen.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
    }

    private func waitFor(timeout: TimeInterval = 15, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { usleep(250_000) }
        return condition()
    }

    private func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        guard let dir = env["SCREENSHOT_DIR"] else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    /// Appends a line to walkthrough.txt in SCREENSHOT_DIR.
    private func note(_ text: String) {
        print("WALKTHROUGH \(name): \(text)")
        guard let dir = env["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("walkthrough.txt")
        let line = Data("\(name): \(text)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? line.write(to: url)
        }
    }
}
