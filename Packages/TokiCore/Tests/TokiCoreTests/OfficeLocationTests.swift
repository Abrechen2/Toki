import XCTest
@testable import TokiCore

final class OfficeLocationTests: XCTestCase {
    private let office = OfficeLocation(latitude: 48.07, longitude: 11.68, radius: 150, name: "Büro", notify: true,
                                        since: Date(timeIntervalSince1970: 2_000_000_000))

    func testOpenStayBeforeTheOfficeWasSetIsStale() {
        XCTAssertTrue(office.isStale(openArrival: Date(timeIntervalSince1970: 1_999_999_000)))
        XCTAssertFalse(office.isStale(openArrival: Date(timeIntervalSince1970: 2_000_000_100)))
    }

    func testOfficeWithoutDateTreatsEveryOpenStayAsStale() {
        var old = office
        old.since = nil
        XCTAssertTrue(old.isStale(openArrival: Date()))
    }

    func testRegionMatchesOnlyTheCurrentCenter() {
        XCTAssertTrue(office.matches(latitude: 48.07, longitude: 11.68))
        XCTAssertFalse(office.matches(latitude: 48.81, longitude: 11.85)) // old place far away
    }

    func testSamePlaceIgnoresNameAndNotifications() {
        var renamed = office
        renamed.name = "Firma"
        renamed.notify = false
        XCTAssertTrue(office.isSamePlace(as: renamed))
        var moved = office
        moved.radius = 200
        XCTAssertFalse(office.isSamePlace(as: moved))
        XCTAssertFalse(office.isSamePlace(as: nil))
    }
}

/// What the automatic entries write as their place is a setting of the office, apart from its name.
final class OfficeEntryPlaceTests: XCTestCase {
    private func office(entryPlace: String? = nil, name: String = "Muster GmbH") -> OfficeLocation {
        OfficeLocation(latitude: 48.07, longitude: 11.68, radius: 150, name: name, notify: true, entryPlace: entryPlace)
    }

    func testDefaultIsBueroNotTheCompanyName() {
        XCTAssertEqual(office().entryPlaceText, "Büro")
    }

    func testCustomTextIsTrimmedAndAnEmptyTextMeansNoPlace() {
        XCTAssertEqual(office(entryPlace: "  Werk 2 ").entryPlaceText, "Werk 2")
        XCTAssertEqual(office(entryPlace: "   ").entryPlaceText, "")
    }

    func testOldSavedOfficesDecodeWithTheDefault() throws {
        let json = #"{"latitude":48.07,"longitude":11.68,"radius":150,"name":"Muster GmbH","notify":true}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(OfficeLocation.self, from: json)
        XCTAssertEqual(decoded.entryPlaceText, "Büro")
        XCTAssertNil(decoded.entryPlace)
    }

    func testChoiceSurvivesJSON() throws {
        let saved = try JSONDecoder().decode(OfficeLocation.self, from: JSONEncoder().encode(office(entryPlace: "Werk 2")))
        XCTAssertEqual(saved.entryPlaceText, "Werk 2")
    }

    func testTheOfficeDayPresetUsesIt() {
        var settings = Settings.default
        settings.office = office(entryPlace: "Büro")
        // a weekday with a target: Monday 3 May 2027 of the standard schedule
        let monday = LocalDate(2027, 5, 3)
        settings.schedule = .standard
        settings.office = office(entryPlace: "Werk 2")
        XCTAssertEqual(Presets.office(for: monday, settings: settings)?.blocks.first?.place, "Werk 2")
        settings.office = office()
        XCTAssertEqual(Presets.office(for: monday, settings: settings)?.blocks.first?.place, "Büro")
    }
}
