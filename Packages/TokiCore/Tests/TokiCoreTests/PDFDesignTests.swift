import XCTest
@testable import TokiCore

final class PDFDesignTests: XCTestCase {
    private func row(_ check: String, style: RowStyle = .normal) -> StatementRow {
        StatementRow(date: LocalDate(2027, 5, 3), weekday: "Mo", place: "–", times: "–", breaks: "–", legalWork: nil,
                     travel: nil, target: nil, credit: nil, delta: nil, kind: "Arbeit", remark: "", check: check, style: style)
    }

    private func statement(_ rows: [StatementRow]) -> MonthStatement {
        var (settings, days) = ReferenceMonth.make()
        settings.blocks.isEnabled = false
        var s = StatementReport.make(month: LocalDate(2027, 5, 1), days: days, settings: settings, homeZone: ReferenceMonth.berlin,
                                     previous: nil, now: Date(timeIntervalSince1970: 1_780_000_000))
        s.rows = rows
        return s
    }

    func testOnlyARedViolationNeedsTheCheckColumn() {
        // Hints, notes and open obligations are not a reason: they stay in the remark column.
        XCTAssertFalse(statement([row("ok"), row("ok (über 9 h: 45 min Pause)"), row("–")]).needsCheckColumn)
        XCTAssertFalse(statement([row("Hinweis: Eintrag fehlt")]).needsCheckColumn)
        XCTAssertFalse(statement([row("Sonntagsarbeit – Ersatzruhetag bis 22.05.")]).needsCheckColumn)
        XCTAssertTrue(statement([row("ok"), row("Verstoß: über 10 h", style: .violation)]).needsCheckColumn)
    }

    func testNoRowsNeedNoColumn() {
        XCTAssertFalse(statement([]).needsCheckColumn)
    }

    func testDefaultsAndStorage() throws {
        let design = StatementDesign()
        XCTAssertEqual(design.checkColumn, .automatic)
        XCTAssertEqual(design.brandName, "")
        XCTAssertNil(design.accentHex)
        XCTAssertEqual(Settings.default.statementDesign, design)
        XCTAssertFalse(String(data: try JSONEncoder().encode(Settings.default), encoding: .utf8)!.contains("statementDesign"))
        var changed = Settings.default
        changed.statementDesign.checkColumn = .never
        changed.statementDesign.accentHex = "B91C1C"
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(back.statementDesign, changed.statementDesign)
    }

    func testAccentHexParses() {
        XCTAssertEqual(StatementDesign.rgb(fromHex: "B91C1C")?.map { $0 }, [0xB9, 0x1C, 0x1C])
        XCTAssertEqual(StatementDesign.rgb(fromHex: "#b91c1c")?.map { $0 }, [0xB9, 0x1C, 0x1C])
        XCTAssertNil(StatementDesign.rgb(fromHex: "xyz"))
        XCTAssertNil(StatementDesign.rgb(fromHex: "B91C1"))
    }
}

final class ListDisplayTests: XCTestCase {
    func testRemarkInsteadOfBreakIsOffAndStaysOutOfOldJSON() throws {
        XCTAssertFalse(Settings.default.listRemarkInsteadOfBreak)
        XCTAssertFalse(String(data: try JSONEncoder().encode(Settings.default), encoding: .utf8)!.contains("listRemark"))
        var changed = Settings.default
        changed.listRemarkInsteadOfBreak = true
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(changed))
        XCTAssertTrue(back.listRemarkInsteadOfBreak)
    }
}
