import XCTest

/// Steps of the quick entry on an empty day, shared by several tests. Times and other kinds go
/// through the one entry sheet ("quickEnterTimes").
extension XCUIApplication {
    /// Closes a time-picker popover by tapping the sheet title; the centre of the dismiss region
    /// can be a control of the sheet below (a kind chip) and would change it.
    func dismissPopover() {
        let region = buttons["PopoverDismissRegion"]
        guard region.waitForExistence(timeout: 3) else { return }
        region.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.085)).tap()
    }

    /// Mehr > Automatik > Automatisch per Ort (the Mehr tab must be open).
    func openOfficeSettings() {
        buttons["automatic"].tap()
        buttons["officeSettings"].tap()
    }

    /// Taps "festhalten" for a month statement and confirms the dialog.
    func keepStatement() {
        buttons["createStatement"].tap()
        confirmKeepDialog()
    }

    func confirmKeepDialog() {
        let confirm = buttons.matching(identifier: "confirmKeep").firstMatch
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
    }

    /// Scrolls the open sheet until the element is on screen.
    @discardableResult
    func scrollTo(_ element: XCUIElement, maxSwipes: Int = 10) -> Bool {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < maxSwipes { swipeUp(); tries += 1 }
        return element.exists && element.isHittable
    }

    /// Taps a toolbar button of the topmost screen; scrolls to find it, as the bar drops its buttons from the
    /// accessibility tree while a long form is scrolled down.
    func tapToolbar(_ name: String) {
        func hittable() -> [XCUIElement] {
            buttons.matching(identifier: name).allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        }
        var tries = 0
        while hittable().isEmpty && tries < 14 { if tries < 5 { swipeDown() } else { swipeUp() }; tries += 1 }
        (hittable().last ?? buttons[name]).tap()
    }

    /// Taps the topmost "Abbrechen": a sheet over the day editor leaves two of them in the tree.
    func tapTopCancel() {
        let all = buttons.matching(identifier: "Abbrechen").allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
        (all.last ?? buttons["Abbrechen"]).tap()
    }

    /// A day row of the month list, scrolled into view (the list renders rows lazily).
    func dayRow(_ iso: String) -> XCUIElement {
        let row = buttons["day-\(iso)"]
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 14 {
            if tries == 0, row.waitForExistence(timeout: 2), row.isHittable { break }
            if tries < 7 { swipeDown() } else { swipeUp() }
            tries += 1
        }
        // A row under the navigation bar is "hittable" but the tap misses it: bring it to the middle.
        if row.exists, row.frame.minY < 120 {
            coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        }
        Thread.sleep(forTimeInterval: 0.6)
        return row
    }

    /// A tab by name; the iOS 27 tab bar is not always reported as a tab bar.
    func tab(_ name: String) -> XCUIElement {
        let inBar = tabBars.buttons[name]
        return inBar.exists ? inBar : descendants(matching: .any).matching(identifier: name).firstMatch
    }

    /// The one button that starts a new entry: the quick button on an empty day, "+ Eintrag" after that.
    var newEntryButton: XCUIElement {
        let ids = ["quickEnterTimes", "addBlock", "addEntry"]
        let deadline = Date().addingTimeInterval(8)
        repeat {
            for id in ids where buttons[id].exists { return buttons[id] }
            _ = buttons["quickEnterTimes"].waitForExistence(timeout: 0.5)
        } while Date() < deadline
        return buttons["addBlock"]
    }

    /// Opens the entry sheet from the empty day's quick section; false when the button is missing.
    @discardableResult
    func openEntrySheetFromQuickEntry() -> Bool {
        let button = buttons["quickEnterTimes"]
        var tries = 0
        while !(button.exists && button.isHittable) && tries < 6 {
            swipeUp()
            tries += 1
        }
        guard button.waitForExistence(timeout: 3) else { return false }
        button.tap()
        return buttons["blockSave"].waitForExistence(timeout: 5)
    }

    /// The sheet's default workday (the schedule's times) added to the open day; the day still has to be saved.
    @discardableResult
    func enterDefaultWorkday() -> Bool {
        guard openEntrySheetFromQuickEntry() else { return false }
        buttons["blockSave"].tap()
        return buttons["Sichern"].waitForExistence(timeout: 5)
    }

    /// One kind ("vacation", "overtimeReduction", "replacementRest" …) through the entry sheet. A day type
    /// is saved and the day editor closed, as the old "Andere Tagesart" did; a replacement rest day goes on
    /// in its own sheet. Returns false when the button or the kind is missing.
    @discardableResult
    func chooseDayType(_ kind: String) -> Bool {
        guard openEntrySheetFromQuickEntry() else { return false }
        if kind != "work" { _ = buttons["Ganzer Tag"].waitForExistence(timeout: 3); buttons["Ganzer Tag"].tap() }
        let item = buttons["kind-\(kind)"]
        guard item.waitForExistence(timeout: 3) else { return false }
        item.tap()
        if kind == "replacementRest" { return true }
        buttons["blockSave"].tap()
        guard buttons["Sichern"].waitForExistence(timeout: 5) else { return false }
        buttons["Sichern"].tap()
        return true
    }
}
