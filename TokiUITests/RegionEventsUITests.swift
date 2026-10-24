import XCTest

/// A phone reports one arrival as "entered" and as "inside" (and one departure twice as well);
/// each must give exactly one message.
final class RegionEventsUITests: XCTestCase {
    func testArrivalReportedTwiceSendsOneMessage() {
        let app = launch(events: "inside,enter")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'läuft seit'"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(sentMessages(app), "1")
    }

    func testDepartureReportedTwiceSendsOneMessage() {
        let app = launch(events: "enter,outside,exit")
        sleep(2)
        XCTAssertEqual(sentMessages(app), "2")
    }

    /// Documentation mode: coming back after more than 15 minutes away sends only "Arbeit oder Pause?";
    /// without the mode the arrival is announced.
    func testReturnAfterAbsenceAsksForTheGap() throws {
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        try XCTSkipIf((now.hour ?? 0) == 0 && (now.minute ?? 0) < 20, "the earlier stay must end today, > 15 min ago")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let earlier = "\(formatter.string(from: Date())) 00:00>\(formatter.string(from: Date())) 00:01"

        let documented = launch(events: "enter", extra: ["TOKI_COMPLIANCE": "1", "TOKI_FAKE_VISITS": earlier])
        XCTAssertEqual(sentMessages(documented), "1")
        XCTAssertTrue(lastMessage(documented).hasSuffix("unterwegs: Arbeit oder Pause?"), lastMessage(documented))
        documented.terminate()

        let legacy = launch(events: "enter", extra: ["TOKI_FAKE_VISITS": earlier])
        XCTAssertEqual(sentMessages(legacy), "1")
        XCTAssertTrue(lastMessage(legacy).hasPrefix("Ankunft erfasst"), lastMessage(legacy))
    }

    private func lastMessage(_ app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["lastMessage"]
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        return element.value as? String ?? ""
    }

    private func launch(events: String, extra: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["TOKI_OFFICE": "48.0,11.0,150,1", "TOKI_REGION_EVENTS": events]
            .merging(extra) { _, new in new }
        app.launch()
        return app
    }

    private func sentMessages(_ app: XCUIApplication) -> String? {
        let element = app.descendants(matching: .any)["sentMessages"]
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        return element.value as? String
    }
}
