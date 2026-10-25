import XCTest

/// Steps of the quick entry on an empty day, shared by several tests.
extension XCUIApplication {
    /// "Andere Tagesart" → one kind ("vacation", "overtimeReduction", "replacementRest" …).
    /// Returns false when the row or the kind is missing.
    @discardableResult
    func chooseDayType(_ kind: String) -> Bool {
        let row = buttons["otherDayType"]
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 6 {
            swipeUp()
            tries += 1
        }
        guard row.waitForExistence(timeout: 3) else { return false }
        row.tap()
        let item = buttons["dayType-\(kind)"]
        guard item.waitForExistence(timeout: 3) else { return false }
        item.tap()
        return true
    }
}
