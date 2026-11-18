import XCTest
@testable import TokiCore

final class TemplateMappingTests: XCTestCase {
    private let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
    private let months = ["Jan", "Feb", "Mar", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]
    private let timeStyles = """
    <?xml version="1.0" encoding="UTF-8"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cellXfs count="3"><xf numFmtId="0"/><xf numFmtId="20"/><xf numFmtId="0"><protection locked="0"/></xf></cellXfs></styleSheet>
    """

    private func ref(_ a1: String) -> CellReference { try! CellReference(a1) }

    private func workbook(
        bodies: [String: String] = [:], cols: String = "", after: String = "", styles: String? = nil, names: [String]? = nil
    ) throws -> WorkbookIndex {
        let sheets = (names ?? months).map { name in
            TestSheet(name: name, xml: "<worksheet \(ns)>\(cols)<sheetData>\(bodies[name] ?? "")</sheetData>\(after)</worksheet>")
        }
        return try WorkbookIndex(archive: XlsxArchive(data: TestWorkbook.make(sheets: sheets, styles: styles)))
    }

    private func mapping(
        columns: [ReportField: Int] = [.start: 3, .end: 4], firstDataRow: Int = 5,
        name: CellAddress? = nil, year: CellAddress? = nil, texts: [AbsenceKind: String] = [:]
    ) -> TemplateMapping {
        TemplateMapping(layout: .perMonth(months), firstDataRow: firstDataRow, columns: columns,
                        employeeName: name, year: year, absenceTexts: texts)
    }

    func testCodableRoundTrip() throws {
        let m = TemplateMapping(layout: .perMonth(months), firstDataRow: 5, columns: [.start: 3, .end: 4],
                                employeeName: CellAddress(sheet: "Jan", cell: ref("B2")), absenceTexts: [.sick: "Krank"])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(m)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"columns\":{\"end\":4,\"start\":3}"), json)
        XCTAssertTrue(json.contains("\"absenceTexts\":{\"sick\":\"Krank\"}"), json)
        XCTAssertEqual(try JSONDecoder().decode(TemplateMapping.self, from: data), m)
        XCTAssertEqual(m.creditNotePrefix, "Urlaubstag-Gutschrift +1")
        XCTAssertFalse(m.wrapsMidnight)
    }

    func testMonthHelpers() throws {
        let m = mapping()
        XCTAssertEqual(try m.months(upTo: 3), 1...3)
        XCTAssertEqual(try m.sheetName(month: 2), "Feb")
        let single = TemplateMapping(layout: .single("Zeit"), firstDataRow: 5, columns: [.start: 3])
        XCTAssertEqual(try single.months(upTo: 3), 3...3)
        XCTAssertEqual(try single.sheetName(month: 7), "Zeit")
    }

    func testMonthHelpersRejectOutOfRangeMonth() {
        let single = TemplateMapping(layout: .single("Zeit"), firstDataRow: 5, columns: [.start: 3])
        for m in [mapping(), single] {
            for month in [0, 13, -1] {
                XCTAssertThrowsError(try m.months(upTo: month)) {
                    XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.monthOutOfRange(month)))
                }
                XCTAssertThrowsError(try m.sheetName(month: month)) {
                    XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.monthOutOfRange(month)))
                }
            }
        }
    }

    func testDecodesStoredJSONWithoutNewerKeys() throws {
        let json = #"{"layout":{"single":{"_0":"Zeit"}},"firstDataRow":5,"columns":{"start":3}}"#
        let m = try JSONDecoder().decode(TemplateMapping.self, from: Data(json.utf8))
        XCTAssertEqual(m, TemplateMapping(layout: .single("Zeit"), firstDataRow: 5, columns: [.start: 3]))
        XCTAssertFalse(m.wrapsMidnight)
        XCTAssertEqual(m.absenceTexts, [:])
        XCTAssertEqual(m.creditNotePrefix, TemplateMapping.defaultCreditNotePrefix)
        XCTAssertNil(m.employeeName)
        XCTAssertNil(m.year)
    }

    func testDecodingDropsUnknownColumnAndAbsenceKeys() throws {
        let json = #"{"layout":{"single":{"_0":"Zeit"}},"firstDataRow":5,"columns":{"start":3,"overtime":9},"absenceTexts":{"sick":"Krank","sabbatical":"S"},"wrapsMidnight":true}"#
        let m = try JSONDecoder().decode(TemplateMapping.self, from: Data(json.utf8))
        XCTAssertEqual(m.columns, [.start: 3])
        XCTAssertEqual(m.absenceTexts, [.sick: "Krank"])
        XCTAssertTrue(m.wrapsMidnight)
    }

    func testExplicitNullCreditPrefixStaysNilAndRoundTrips() throws {
        let json = #"{"layout":{"single":{"_0":"Zeit"}},"firstDataRow":5,"columns":{"start":3},"creditNotePrefix":null}"#
        let m = try JSONDecoder().decode(TemplateMapping.self, from: Data(json.utf8))
        XCTAssertNil(m.creditNotePrefix)
        XCTAssertNil(try JSONDecoder().decode(TemplateMapping.self, from: JSONEncoder().encode(m)).creditNotePrefix)
    }

    func testSheetLayoutJSONShapeIsPinned() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(SheetLayout.single("Zeit")), as: UTF8.self), #"{"single":{"_0":"Zeit"}}"#)
        XCTAssertEqual(String(decoding: try encoder.encode(SheetLayout.perMonth(["A", "B"])), as: UTF8.self), #"{"perMonth":{"_0":["A","B"]}}"#)
    }

    func testNameAndYearSameCellRejected() throws {
        let cell = CellAddress(sheet: "Jan", cell: ref("C2"))
        XCTAssertThrowsError(try mapping(name: cell, year: cell).validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.nameAndYearSameCell))
        }
    }

    func testNoColumnsRejected() throws {
        XCTAssertThrowsError(try mapping(columns: [:]).validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.noColumns))
        }
    }

    func testValidMappingHasNoIssues() throws {
        let wb = try workbook(cols: "<cols><col min=\"3\" max=\"4\" width=\"9\" style=\"1\"/></cols>", styles: timeStyles)
        XCTAssertEqual(try mapping().validate(against: wb), [])
    }

    func testElevenNamesRejected() throws {
        let wb = try workbook()
        var m = mapping()
        m.layout = .perMonth(Array(months.dropLast()))
        XCTAssertThrowsError(try m.validate(against: wb)) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.perMonthNeedsTwelveDistinctNames))
        }
    }

    func testDuplicateSheetNamesRejected() throws {
        var m = mapping()
        m.layout = .perMonth(Array(months.dropLast()) + ["Jan"])
        XCTAssertThrowsError(try m.validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.perMonthNeedsTwelveDistinctNames))
        }
    }

    func testDuplicateColumnRejected() throws {
        let m = mapping(columns: [.start: 3, .end: 3])
        XCTAssertThrowsError(try m.validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.duplicateColumn(.start, .end)))
        }
    }

    func testFirstDataRowBelowOneRejected() throws {
        XCTAssertThrowsError(try mapping(firstDataRow: 0).validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.firstDataRowOutOfRange(0)))
        }
    }

    func testDataRowsOutOfBoundsRejected() throws {
        XCTAssertThrowsError(try mapping(firstDataRow: CellReference.maxRow - 10).validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.dataRowsOutOfBounds(CellReference.maxRow - 10)))
        }
    }

    func testColumnOutOfBoundsRejected() throws {
        XCTAssertThrowsError(try mapping(columns: [.start: 16_385]).validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.columnOutOfRange(.start, 16_385)))
        }
    }

    func testHeaderCellInDataColumnRejected() throws {
        let m = mapping(name: CellAddress(sheet: "Jan", cell: ref("C6")))
        XCTAssertThrowsError(try m.validate(against: try workbook())) {
            XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.headerCellInDataColumn(CellAddress(sheet: "Jan", cell: ref("C6")))))
        }
    }

    func testHeaderCellAboveDataRowsAccepted() throws {
        let m = mapping(name: CellAddress(sheet: "Jan", cell: ref("C2")), year: CellAddress(sheet: "Jan", cell: ref("D2")))
        XCTAssertNoThrow(try m.validate(against: try workbook()))
    }

    func testNameCellOnUnrelatedSheetIsNotInDataColumn() throws {
        let wb = try workbook(names: months + ["Info"])
        let m = mapping(name: CellAddress(sheet: "Info", cell: ref("C6")))
        XCTAssertNoThrow(try m.validate(against: wb))
    }

    func testMissingSheet() throws {
        let wb = try workbook(names: Array(months.dropLast()) + ["Dezember"])
        XCTAssertThrowsError(try mapping().validate(against: wb)) {
            XCTAssertEqual($0 as? TemplateExportError, .missingSheet("Dez"))
        }
    }

    func testFormulaTarget() throws {
        let wb = try workbook(bodies: ["Feb": "<row r=\"7\"><c r=\"D7\"><f>C7+1</f><v>1</v></c></row>"])
        XCTAssertThrowsError(try mapping().validate(against: wb)) {
            XCTAssertEqual($0 as? TemplateExportError, .cellHasFormula(sheet: "Feb", cell: "D7"))
        }
    }

    func testHugeArrayFormulaRangeRefusedQuickly() throws {
        let wb = try workbook(bodies: ["Jan": "<row r=\"1\"><c r=\"A1\"><f t=\"array\" ref=\"A1:XFD1048576\">1</f><v>1</v></c></row>"])
        let begin = Date()
        XCTAssertThrowsError(try mapping().validate(against: wb)) {
            XCTAssertEqual($0 as? TemplateExportError, .cellHasFormula(sheet: "Jan", cell: "C5"))
        }
        XCTAssertLessThan(Date().timeIntervalSince(begin), 1.0)
    }

    func testFormulaOutsideTargetsIgnored() throws {
        let wb = try workbook(bodies: ["Feb": "<row r=\"7\"><c r=\"E7\"><f>C7+1</f><v>1</v></c></row><row r=\"40\"><c r=\"C40\"><f>1</f></c></row>"])
        XCTAssertNoThrow(try mapping().validate(against: wb))
    }

    func testFormulaInDay30OfFebruaryIgnoredButJanChecked() throws {
        let wb = try workbook(bodies: ["Feb": "<row r=\"34\"><c r=\"C34\"><f>1</f></c></row>"])
        XCTAssertNoThrow(try mapping().validate(against: wb))
        let wb2 = try workbook(bodies: ["Feb": "<row r=\"33\"><c r=\"C33\"><f>1</f></c></row>"])
        XCTAssertThrowsError(try mapping().validate(against: wb2))
    }

    func testLockedTarget() throws {
        let wb = try workbook(after: "<sheetProtection sheet=\"1\"/>", styles: timeStyles)
        XCTAssertThrowsError(try mapping().validate(against: wb)) {
            XCTAssertEqual($0 as? TemplateExportError, .cellLocked(sheet: "Jan", cell: "C5"))
        }
    }

    func testUnlockedColumnsOnProtectedSheetPass() throws {
        let wb = try workbook(cols: "<cols><col min=\"3\" max=\"4\" width=\"9\" style=\"2\"/></cols>",
                              after: "<sheetProtection sheet=\"1\"/>", styles: timeStyles)
        let issues = try mapping().validate(against: wb)
        XCTAssertEqual(issues.count, 24)
    }

    func testGeneralFormattedTimeColumnWarns() throws {
        let wb = try workbook()
        let issues = try mapping(columns: [.start: 3]).validate(against: wb)
        XCTAssertEqual(issues.count, 12)
        XCTAssertEqual(issues.first, MappingIssue(kind: .timeColumnNotTimeFormatted(.start), sheet: "Jan"))
        XCTAssertEqual(issues.last?.sheet, "Dez")
    }

    func testAbsenceTextNotInListWarns() throws {
        let list = "<dataValidations count=\"1\"><dataValidation type=\"list\" sqref=\"G5:G35\"><formula1>\"Urlaub,Krank\"</formula1></dataValidation></dataValidations>"
        let wb = try workbook(after: list)
        let m = mapping(columns: [.absence: 7], texts: [.sick: "Krankheit", .vacation: "Urlaub"])
        let issues = try m.validate(against: wb)
        XCTAssertEqual(issues.count, 12)
        XCTAssertEqual(issues.first, MappingIssue(kind: .absenceTextNotInList(.sick), sheet: "Jan"))
    }

    func testWholeColumnValidationDoesNotBlockValidate() throws {
        let list = "<dataValidations count=\"1\"><dataValidation type=\"list\" sqref=\"G:G\"><formula1>\"Urlaub\"</formula1></dataValidation></dataValidations>"
        let wb = try workbook(after: list)
        let issues = try mapping(columns: [.absence: 7], texts: [.sick: "Krank"]).validate(against: wb)
        XCTAssertEqual(issues, [])
    }

    func testSingleLayout() throws {
        let wb = try workbook(cols: "<cols><col min=\"3\" max=\"3\" width=\"9\" style=\"1\"/></cols>", styles: timeStyles, names: ["Zeit"])
        let m = TemplateMapping(layout: .single("Zeit"), firstDataRow: 5, columns: [.start: 3])
        XCTAssertEqual(try m.validate(against: wb), [])
        let bad = TemplateMapping(layout: .single("Nope"), firstDataRow: 5, columns: [.start: 3])
        XCTAssertThrowsError(try bad.validate(against: wb)) {
            XCTAssertEqual($0 as? TemplateExportError, .missingSheet("Nope"))
        }
    }
}
