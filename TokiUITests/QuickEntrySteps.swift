import XCTest

/// Steps of the quick entry on an empty day, shared by several tests. Times and other kinds go
/// through the one entry sheet ("quickEnterTimes").
extension XCUIApplication {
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
