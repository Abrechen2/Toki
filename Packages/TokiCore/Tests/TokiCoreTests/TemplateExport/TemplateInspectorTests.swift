import XCTest
@testable import TokiCore

final class TemplateInspectorTests: XCTestCase {
    private let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""

    /// Worksheet with inline-string cells given as (A1, text) pairs, grouped into rows.
    private func sheet(_ name: String, _ cells: [(String, String)], validation: String = "") -> TestSheet {
        let byRow = Dictionary(grouping: cells) { (try! CellReference($0.0)).row }
        let rows = byRow.keys.sorted().map { row -> String in
            let items = byRow[row]!.sorted { (try! CellReference($0.0)).column < (try! CellReference($1.0)).column }
                .map { "<c r=\"\($0.0)\" t=\"inlineStr\"><is><t>\($0.1)</t></is></c>" }.joined()
            return "<row r=\"\(row)\">\(items)</row>"
        }.joined()
        return TestSheet(name: name, xml: "<worksheet \(ns)><sheetData>\(rows)</sheetData>\(validation)</worksheet>")
    }

    private let deHeader: [(String, String)] = [
        ("A1", "Zeiterfassung"), ("A4", "Datum"), ("B4", "Wochentag"), ("C4", "Beginn"), ("D4", "Pause von"),
        ("E4", "Pause bis"), ("F4", "Ende"), ("G4", "Abwesenheit"), ("L4", "Bemerkung"),
    ]
    private let deMonths = ["Jan", "Feb", "Mrz", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]

    private func deWorkbook(months: [String], header: [(String, String)]? = nil, list: String? = nil) -> Data {
        let validation = list.map {
            "<dataValidations count=\"1\"><dataValidation type=\"list\" sqref=\"G5:G35\"><formula1>\"\($0)\"</formula1></dataValidation></dataValidations>"
        } ?? ""
        var sheets = months.map { sheet($0, header ?? deHeader, validation: validation) }
        sheets.append(sheet("Einstellungen", [("A3", "Name"), ("B3", "Erika Muster"), ("A4", "Jahr"), ("B4", "2026")]))
        return TestWorkbook.make(sheets: sheets)
    }

    private func addr(_ sheet: String, _ a1: String) -> CellAddress { CellAddress(sheet: sheet, cell: try! CellReference(a1)) }

    func testSuggestsGermanPerMonthTemplate() throws {
        let data = deWorkbook(months: deMonths, list: "urlaub,KRANK,Sonderurlaub,Feiertag")
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: data))
        XCTAssertEqual(mapping.layout, .perMonth(deMonths))
        XCTAssertEqual(mapping.firstDataRow, 5)
        XCTAssertEqual(mapping.columns, [.start: 3, .breakStart: 4, .breakEnd: 5, .end: 6, .absence: 7, .note: 12])
        XCTAssertEqual(mapping.employeeName, addr("Einstellungen", "B3"))
        XCTAssertEqual(mapping.year, addr("Einstellungen", "B4"))
        XCTAssertEqual(mapping.absenceTexts, [
            .vacation: "urlaub", .sick: "KRANK", .specialLeave: "Sonderurlaub", .publicHoliday: "Feiertag",
        ])
        XCTAssertEqual(mapping.creditNotePrefix, TemplateMapping.defaultCreditNotePrefix)
        XCTAssertFalse(mapping.wrapsMidnight)
    }

    func testDefaultAbsenceTextsWithoutList() throws {
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: deWorkbook(months: deMonths)))
        XCTAssertEqual(mapping.absenceTexts, [.vacation: "Urlaub", .sick: "Krank", .specialLeave: "Sonderurlaub"])
    }

    func testEnglishListEntriesAreRecognised() throws {
        let data = deWorkbook(months: deMonths, list: "Vacation,Sick,Special leave,Holiday")
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: data))
        XCTAssertEqual(mapping.absenceTexts, [
            .vacation: "Vacation", .sick: "Sick", .specialLeave: "Special leave", .publicHoliday: "Holiday",
        ])
    }

    func testNumericMonthSheetsAreSortedInCalendarOrder() throws {
        let names = (1...12).map { String(format: "%02d", $0) }
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: deWorkbook(months: names.reversed())))
        XCTAssertEqual(mapping.layout, .perMonth(names))
    }

    func testLongEnglishMonthNamesMatchCaseInsensitively() throws {
        let names = ["January", "february", " March ", "April", "May", "June", "July", "August", "September", "October",
                     "November", "December"]
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: deWorkbook(months: names)))
        XCTAssertEqual(mapping.layout, .perMonth(names))
    }

    func testIncompleteMonthSheetsFallBackToSingleSheet() throws {
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: deWorkbook(months: Array(deMonths.dropLast()))))
        XCTAssertEqual(mapping.layout, .single("Jan"))
    }

    func testSuggestsEnglishSingleSheetTemplate() throws {
        let data = TestWorkbook.make(sheets: [sheet("Timesheet", [
            ("A1", "Timesheet"), ("A2", "Date"), ("B2", "Start"), ("C2", "Break"), ("D2", "End"), ("E2", "Notes"),
        ])])
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: data))
        XCTAssertEqual(mapping.layout, .single("Timesheet"))
        XCTAssertEqual(mapping.firstDataRow, 3)
        XCTAssertEqual(mapping.columns, [.start: 2, .breakDuration: 3, .end: 4, .note: 5])
        XCTAssertNil(mapping.employeeName)
        XCTAssertNil(mapping.year)
    }

    func testNoKeywordsGivesNil() throws {
        let data = TestWorkbook.make(sheets: [sheet("Daten", [("A1", "Datum"), ("B1", "Kalenderwoche"), ("C1", "Betrag")])])
        XCTAssertNil(try TemplateInspector.suggest(template: data))
    }

    func testSingleHitRowIsNotAHeader() throws {
        let data = TestWorkbook.make(sheets: [sheet("Daten", [("A1", "Beginn"), ("B1", "Datum")])])
        XCTAssertNil(try TemplateInspector.suggest(template: data))
    }

    func testPauseHeadersDoNotCountAsStartOrEnd() throws {
        let header = [("A2", "Arbeitsbeginn"), ("B2", "Pause Beginn"), ("C2", "Pause Ende"), ("D2", "Arbeitsende"),
                      ("E2", "Break start"), ("F2", "Lunch break")]
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: TestWorkbook.make(sheets: [sheet("Z", header)])))
        XCTAssertEqual(mapping.columns, [.start: 1, .breakStart: 2, .breakEnd: 3, .end: 4, .breakDuration: 6])
    }

    func testVonAndBisAloneAreIgnoredAndLeftmostColumnWins() throws {
        let header = [("A1", "von"), ("B1", "bis"), ("C1", "Ende"), ("D1", "Gehen"), ("E1", "Kommen")]
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: TestWorkbook.make(sheets: [sheet("Z", header)])))
        XCTAssertEqual(mapping.columns, [.end: 3, .start: 5])
    }

    func testHeaderRowOfMonthSheetsIsNotUsedForNameLookup() throws {
        var header = deHeader
        header.append(("N4", "Name"))
        header.append(("O4", "Bemerkung 2"))
        let mapping = try XCTUnwrap(TemplateInspector.suggest(template: deWorkbook(months: deMonths, header: header)))
        XCTAssertEqual(mapping.employeeName, addr("Einstellungen", "B3"))
    }
}
