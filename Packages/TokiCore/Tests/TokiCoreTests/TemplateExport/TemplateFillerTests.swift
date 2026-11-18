import XCTest
@testable import TokiCore

final class TemplateFillerTests: XCTestCase {
    private let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
    private let months = ["Jan", "Feb", "Mrz", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]
    private let styles = """
    <?xml version="1.0" encoding="UTF-8"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="20"/></cellXfs></styleSheet>
    """

    private let unlockedStyles = """
    <?xml version="1.0" encoding="UTF-8"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cellXfs count="3"><xf numFmtId="0"/><xf numFmtId="20"/><xf numFmtId="20"><protection locked="0"/></xf></cellXfs></styleSheet>
    """

    private func ref(_ a1: String) -> CellReference { try! CellReference(a1) }

    /// Synthetic layout: header row 4, days from row 5, inputs C-G and L, shared formula H5:H35.
    private func monthSheet(formulaOverride: Bool = false) -> String {
        var rows = "<row r=\"4\"><c r=\"C4\" t=\"s\"><v>0</v></c></row>"
        for r in 5...35 {
            let h = r == 5 ? "<c r=\"H5\"><f t=\"shared\" ref=\"H5:H35\" si=\"0\">F5-C5</f><v>0</v></c>"
                           : "<c r=\"H\(r)\"><f t=\"shared\" si=\"0\"/><v>0</v></c>"
            let inputs = ["C", "D", "E", "F", "G"].map { "<c r=\"\($0)\(r)\" s=\"1\"/>" }.joined()
            rows += "<row r=\"\(r)\">\(inputs)\(h)<c r=\"L\(r)\" s=\"1\"/></row>"
        }
        if formulaOverride { rows = rows.replacingOccurrences(of: "<c r=\"C8\" s=\"1\"/>", with: "<c r=\"C8\"><f>1+1</f><v>2</v></c>") }
        return "<worksheet \(ns)><dimension ref=\"C4:L35\"/><sheetData>\(rows)</sheetData></worksheet>"
    }

    private func template(badMarch: Bool = false) -> Data {
        var sheets = [TestSheet(name: "Einstellungen", xml: "<worksheet \(ns)><sheetData><row r=\"2\"><c r=\"B2\"/></row><row r=\"3\"><c r=\"B3\"/></row></sheetData></worksheet>")]
        sheets += months.map { TestSheet(name: $0, xml: monthSheet(formulaOverride: badMarch && $0 == "Mrz")) }
        return TestWorkbook.make(sheets: sheets, sharedStrings: ["Datum"], styles: styles,
                                 workbookExtras: "<calcPr calcId=\"191029\"/>")
    }

    private func mapping(
        wraps: Bool = false, texts: [AbsenceKind: String] = [:], note: Bool = true, prefix: String? = TemplateMapping.defaultCreditNotePrefix
    ) -> TemplateMapping {
        var columns: [ReportField: Int] = [.start: 3, .breakStart: 4, .breakEnd: 5, .end: 6, .absence: 7]
        if note { columns[.note] = 12 }
        return TemplateMapping(
            layout: .perMonth(months), firstDataRow: 5, columns: columns,
            employeeName: CellAddress(sheet: "Einstellungen", cell: ref("B2")),
            year: CellAddress(sheet: "Einstellungen", cell: ref("B3")),
            absenceTexts: texts, creditNotePrefix: prefix, wrapsMidnight: wraps)
    }

    private func workDay(_ day: Int, month: Int = 1, start: Int = 480, end: Int = 990, credit: Bool = false, note: String? = nil,
                         absence: AbsenceKind? = nil, collapsed: Bool = false) -> ReportDay {
        ReportDay(day: day, month: month, year: 2027, start: start, breakStart: 720, breakEnd: 750, breakMinutes: 30, end: end,
                  absence: absence, vacationCredit: credit, note: note, collapsedBreaks: collapsed)
    }

    private func fill(_ data: Data, _ m: TemplateMapping? = nil, through: Int = 1, days: [ReportDay]) throws -> FillResult {
        try TemplateFiller.fill(template: data, mapping: m ?? mapping(), employeeName: "Erika Muster",
                                year: 2027, throughMonth: through, days: days)
    }

    private func fill(_ m: TemplateMapping? = nil, through: Int = 1, days: [ReportDay]) throws -> FillResult {
        try fill(template(), m, through: through, days: days)
    }

    private func index(_ data: Data) throws -> WorkbookIndex { try WorkbookIndex(archive: XlsxArchive(data: data)) }

    private func text(_ data: Data, _ sheet: String, _ a1: String) throws -> String? {
        try index(data).cellText(sheet: sheet, at: ref(a1))
    }

    private func sheetXML(_ data: Data, _ sheet: String) throws -> String {
        let archive = try XlsxArchive(data: data)
        return try archive.partString(try WorkbookIndex(archive: archive).sheetPath(sheet))
    }

    func testFillsJanuaryRow() throws {
        let result = try fill(days: [workDay(4)])
        let xml = try sheetXML(result.data, "Jan")
        for (cell, minutes) in [("C8", 480), ("D8", 720), ("E8", 750), ("F8", 990)] {
            XCTAssertTrue(xml.contains(try cellMarkup(Double(minutes) / 1440, cell)), cell)
        }
        XCTAssertTrue(xml.contains("<c r=\"H8\"><f t=\"shared\" si=\"0\"/><v>0</v></c>"))
        XCTAssertTrue(xml.contains("<f t=\"shared\" ref=\"H5:H35\" si=\"0\">F5-C5</f>"))
        XCTAssertEqual(result.warnings, [])
    }

    func testFillsJanuaryToMarch() throws {
        let original = template()
        let result = try fill(original, through: 3, days: [workDay(4), workDay(2, month: 3)])
        XCTAssertNotEqual(try sheetXML(result.data, "Mrz"), try sheetXML(original, "Mrz"))
        XCTAssertNotEqual(try sheetXML(result.data, "Jan"), try sheetXML(original, "Jan"))
        XCTAssertEqual(try sheetXML(result.data, "Apr"), try sheetXML(original, "Apr"))
        XCTAssertEqual(try sheetXML(result.data, "Dez"), try sheetXML(original, "Dez"))
    }

    func testSingleLayoutWritesOnlyTheRequestedMonth() throws {
        let single = TestWorkbook.make(sheets: [TestSheet(name: "Zeit", xml: monthSheet())], sharedStrings: ["Datum"], styles: styles,
                                       workbookExtras: "<calcPr calcId=\"191029\"/>")
        let m = TemplateMapping(layout: .single("Zeit"), firstDataRow: 5, columns: [.start: 3, .end: 6])
        let result = try fill(single, m, through: 3, days: [workDay(2, month: 3, start: 500), workDay(4, month: 1), workDay(5, month: 4)])
        let xml = try sheetXML(result.data, "Zeit")
        XCTAssertTrue(xml.contains(try cellMarkup(500.0 / 1440, "C6")))
        XCTAssertNil(try text(result.data, "Zeit", "C8"))
        XCTAssertNil(try text(result.data, "Zeit", "C9"))
    }

    func testWritesHeaderCells() throws {
        let result = try fill(days: [])
        XCTAssertEqual(try text(result.data, "Einstellungen", "B2"), "Erika Muster")
        XCTAssertEqual(try text(result.data, "Einstellungen", "B3"), "2027")
    }

    func testUnmappedAbsenceThrows() {
        XCTAssertThrowsError(try fill(days: [workDay(4, absence: .childSick)])) {
            XCTAssertEqual($0 as? TemplateExportError, .unmappedAbsence(.childSick))
        }
    }

    func testAbsenceTextWrittenAlongsideWork() throws {
        let result = try fill(mapping(texts: [.sick: "Krank"]), days: [workDay(4, absence: .sick)])
        XCTAssertEqual(try text(result.data, "Jan", "G8"), "Krank")
        XCTAssertNotNil(try text(result.data, "Jan", "C8"))
    }

    func testCreditOnWorkedSaturday() throws {
        let result = try fill(days: [workDay(2, credit: true, note: "Australien")])
        XCTAssertEqual(try text(result.data, "Jan", "L6"), "Urlaubstag-Gutschrift +1 – Australien")
        XCTAssertNotNil(try text(result.data, "Jan", "C6"))
        XCTAssertNil(try text(result.data, "Jan", "G6"))
    }

    func testCreditWithoutNoteBecomesPrefixOnly() throws {
        let result = try fill(days: [workDay(2, credit: true)])
        XCTAssertEqual(try text(result.data, "Jan", "L6"), "Urlaubstag-Gutschrift +1")
    }

    func testCreditOnlyDayUsesAbsenceText() throws {
        let m = mapping(texts: [.vacationCredit: "Urlaub"])
        let day = ReportDay(day: 2, month: 1, year: 2027, start: nil, breakStart: nil, breakEnd: nil, breakMinutes: nil, end: nil,
                            absence: nil, vacationCredit: true, note: nil, collapsedBreaks: false)
        let result = try fill(m, days: [day])
        XCTAssertEqual(try text(result.data, "Jan", "G6"), "Urlaub")
    }

    func testCreditOnlyDayWithoutNoteColumnUsesAbsenceText() throws {
        let m = mapping(texts: [.vacationCredit: "Urlaub"], note: false)
        let day = ReportDay(day: 2, month: 1, year: 2027, start: nil, breakStart: nil, breakEnd: nil, breakMinutes: nil, end: nil,
                            absence: nil, vacationCredit: true, note: nil, collapsedBreaks: false)
        XCTAssertEqual(try text(fill(m, days: [day]).data, "Jan", "G6"), "Urlaub")
    }

    func testOtherAbsenceWithSameTextDoesNotRepresentCredit() {
        let m = mapping(texts: [.vacationCredit: "Frei", .sick: "Frei"], note: false)
        XCTAssertThrowsError(try fill(m, days: [workDay(2, credit: true, absence: .sick)])) {
            XCTAssertEqual($0 as? TemplateExportError, .creditNotRepresentable(day: 2, month: 1))
        }
    }

    func testFillOfRealisticWorkbookIsFast() throws {
        let columns = (3...17).map { try! CellReference(column: $0, row: 1).a1.dropLast() }
        var rows = ""
        for r in 5...44 {
            rows += "<row r=\"\(r)\">" + columns.enumerated().map { "<c r=\"\($0.element)\(r)\" s=\"2\"/>" }.joined() + "</row>"
        }
        let sheetXML = "<worksheet \(ns)><sheetData>\(rows)</sheetData><sheetProtection sheet=\"1\"/></worksheet>"
        let big = TestWorkbook.make(sheets: months.map { TestSheet(name: $0, xml: sheetXML) }, styles: unlockedStyles)
        let m = TemplateMapping(layout: .perMonth(months), firstDataRow: 5,
                                columns: [.start: 3, .breakStart: 4, .breakEnd: 5, .end: 6, .absence: 7, .note: 12])
        let begin = Date()
        _ = try fill(big, m, through: 12, days: [workDay(4)])
        XCTAssertLessThan(Date().timeIntervalSince(begin), 2.0)
    }

    func testCreditWithoutNoteColumnThrows() {
        XCTAssertThrowsError(try fill(mapping(note: false), days: [workDay(2, credit: true)])) {
            XCTAssertEqual($0 as? TemplateExportError, .creditNotRepresentable(day: 2, month: 1))
        }
    }

    func testCreditWithoutPrefixThrows() {
        XCTAssertThrowsError(try fill(mapping(prefix: nil), days: [workDay(2, credit: true)])) {
            XCTAssertEqual($0 as? TemplateExportError, .creditNotRepresentable(day: 2, month: 1))
        }
    }

    func testOvernightWithoutWrapThrows() {
        XCTAssertThrowsError(try fill(days: [workDay(4, start: 1320, end: 1800)])) {
            XCTAssertEqual($0 as? TemplateExportError, .crossesMidnight(day: 4, month: 1))
        }
    }

    func testOvernightWithWrapWritesFractions() throws {
        let result = try fill(mapping(wraps: true), days: [workDay(4, start: 1320, end: 1800)])
        let xml = try sheetXML(result.data, "Jan")
        XCTAssertTrue(xml.contains(try cellMarkup(1320.0 / 1440, "C8")))
        XCTAssertTrue(xml.contains(try cellMarkup(360.0 / 1440, "F8")))
    }

    func testMidnightExactlyIsOne() throws {
        let result = try fill(days: [workDay(4, start: 1000, end: 1440)])
        XCTAssertTrue(try sheetXML(result.data, "Jan").contains(try cellMarkup(1.0, "F8")))
    }

    func testReExportClearsDeletedDay() throws {
        let first = try fill(days: [workDay(4), workDay(5)])
        let second = try fill(first.data, days: [workDay(4)])
        XCTAssertNotNil(try text(second.data, "Jan", "C8"))
        XCTAssertNil(try text(second.data, "Jan", "C9"))
        XCTAssertNil(try text(second.data, "Jan", "F9"))
    }

    func testIdempotent() throws {
        let days = [workDay(4), workDay(2, credit: true, note: "x")]
        let first = try fill(days: days)
        let second = try fill(first.data, days: days)
        for sheet in ["Jan", "Feb", "Einstellungen"] {
            XCTAssertEqual(try sheetXML(first.data, sheet), try sheetXML(second.data, sheet))
        }
    }

    func testErrorWritesNothing() {
        XCTAssertThrowsError(try fill(template(badMarch: true), through: 3, days: [workDay(4)])) {
            XCTAssertEqual($0 as? TemplateExportError, .cellHasFormula(sheet: "Mrz", cell: "C8"))
        }
    }

    func testFormulaErrorCarriesSheetName() {
        var m = mapping()
        m.columns[.note] = 8
        XCTAssertThrowsError(try fill(m, days: [])) {
            XCTAssertEqual($0 as? TemplateExportError, .cellHasFormula(sheet: "Jan", cell: "H5"))
        }
    }

    func testThroughMonthOutOfRangeThrows() {
        for month in [0, 13] {
            XCTAssertThrowsError(try fill(through: month, days: [])) {
                XCTAssertEqual($0 as? TemplateExportError, .invalidMapping(.monthOutOfRange(month)))
            }
        }
    }

    func testFullCalcOnLoadSet() throws {
        let result = try fill(days: [])
        let archive = try XlsxArchive(data: result.data)
        let workbook = try archive.partString(try WorkbookIndex(archive: archive).workbookPath)
        XCTAssertTrue(workbook.contains("fullCalcOnLoad=\"1\""))
    }

    func testUnpatchableWorkbookXMLThrows() {
        XCTAssertThrowsError(try TemplateFiller.forcedFullCalc("<workbook/>")) {
            XCTAssertEqual($0 as? TemplateExportError, .unsupportedXML("calcPr"))
        }
    }

    func testEscapedNoteSurvives() throws {
        let result = try fill(days: [workDay(4, note: "A & B <c> \"d\"")])
        XCTAssertEqual(try text(result.data, "Jan", "L8"), "A & B <c> \"d\"")
    }

    func testWarningsForCollapsedAndShortenedText() throws {
        let long = String(repeating: "x", count: 40_000)
        let result = try fill(days: [workDay(4, note: long, collapsed: true)])
        XCTAssertEqual(result.warnings, [FillWarning(day: 4, month: 1, kind: .breaksCollapsed),
                                         FillWarning(day: 4, month: 1, kind: .textShortened)])
    }

    func testIgnoresOtherYearsOutOfRangeMonthsAndImpossibleDays() throws {
        var otherYear = workDay(4); otherYear.year = 2026
        let result = try fill(days: [otherYear, workDay(4, month: 2), workDay(31, month: 2)])
        XCTAssertNil(try text(result.data, "Jan", "C8"))
        XCTAssertEqual(try sheetXML(result.data, "Feb"), try sheetXML(template(), "Feb"))
    }

    func testFirstDuplicateWins() throws {
        let result = try fill(days: [workDay(4, start: 480), workDay(4, start: 500)])
        XCTAssertTrue(try sheetXML(result.data, "Jan").contains(try cellMarkup(480.0 / 1440, "C8")))
    }

    func testReturnsMappingIssues() throws {
        let result = try TemplateFiller.fill(template: template(), mapping: mapping(), employeeName: nil, year: 2027, throughMonth: 1, days: [])
        XCTAssertEqual(result.mappingIssues, try mapping().validate(against: index(template())))
        XCTAssertNil(try text(result.data, "Einstellungen", "B2"))
    }

    func testWritesSampleWhenRequested() throws {
        guard let path = ProcessInfo.processInfo.environment["ZK_XLSX_OUT"] else { throw XCTSkip("ZK_XLSX_OUT not set") }
        let result = try fill(mapping(texts: [.sick: "Krank"]), through: 2, days: [
            workDay(4), workDay(2, credit: true, note: "Australien"), workDay(5, absence: .sick), workDay(1, month: 2),
        ])
        try result.data.write(to: URL(fileURLWithPath: path))
    }

    /// The synthetic employer template itself, for app-level checks on a simulator.
    func testWritesTemplateWhenRequested() throws {
        guard let path = ProcessInfo.processInfo.environment["TOKI_TEMPLATE_OUT"] else { throw XCTSkip("TOKI_TEMPLATE_OUT not set") }
        try template().write(to: URL(fileURLWithPath: path))
        try JSONEncoder().encode(try mapping(texts: [
            .vacation: "Urlaub", .sick: "Krank", .childSick: "Kind krank", .publicHoliday: "Feiertag",
            .specialLeave: "Sonderurlaub", .overtimeReduction: "Abbau",
        ])).write(to: URL(fileURLWithPath: path + ".mapping.json"))
    }

    /// The app stores the mapping as JSON and reads it back.
    func testMappingSurvivesJSON() throws {
        let original = try mapping(wraps: true, texts: [.sick: "Krank"])
        XCTAssertEqual(try JSONDecoder().decode(TemplateMapping.self, from: JSONEncoder().encode(original)), original)
    }

    /// Markup the patcher writes for a number cell; derived from the patcher's own formatter.
    private func cellMarkup(_ value: Double, _ cell: String) throws -> String {
        "<c r=\"\(cell)\" s=\"1\"><v>\(try SheetXMLPatcher.format(value))</v></c>"
    }
}

