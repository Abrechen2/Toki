import XCTest
@testable import TokiCore

final class SheetXMLPatcherTests: XCTestCase {
    private let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""

    private func sheet(_ rows: String, head: String = "") -> String {
        "<worksheet \(ns)>\(head)<sheetData>\(rows)</sheetData></worksheet>"
    }

    private func ref(_ a1: String) -> CellReference { try! CellReference(a1) }

    private func apply(_ xml: String, _ edits: [String: CellValue]) throws -> String {
        let mapped = Dictionary(uniqueKeysWithValues: edits.map { (ref($0.key), $0.value) })
        return try SheetXMLPatcher(xml: xml).applying(mapped).xml
    }

    private func assertFormulaRefused(_ xml: String, _ cell: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try apply(xml, [cell: .number(1)]), file: file, line: line) {
            XCTAssertEqual($0 as? TemplateExportError, .cellHasFormula(sheet: "", cell: cell), file: file, line: line)
        }
    }

    func testOverflowingRowNumberIsRejected() {
        let xml = sheet("<row r=\"9223372036854775807\"><c r=\"A1\"/></row><row><c><v>2</v></c></row>")
        XCTAssertThrowsError(try apply(xml, ["A1": .number(1)])) {
            guard case .unsupportedXML = $0 as? TemplateExportError ?? .missingPart("") else { return XCTFail("\($0)") }
        }
    }

    func testSetsNumberKeepsStyle() throws {
        let out = try apply(sheet("<row r=\"5\"><c r=\"C5\" s=\"7\"/></row>"), ["C5": .number(7.5)])
        XCTAssertEqual(out, sheet("<row r=\"5\"><c r=\"C5\" s=\"7\"><v>7.5</v></c></row>"))
    }

    func testDropsRichValueMetadataOnRewrite() throws {
        let out = try apply(sheet("<row r=\"1\"><c r=\"A1\" vm=\"1\" s=\"2\" t=\"e\"><v>#VALUE!</v></c><c r=\"B1\" t=\"e\" vm=\"3\"><v>#VALUE!</v></c></row>"),
                            ["A1": .number(5), "B1": .text("x")])
        XCTAssertEqual(out, sheet("<row r=\"1\"><c r=\"A1\" s=\"2\"><v>5</v></c><c r=\"B1\" t=\"inlineStr\"><is><t xml:space=\"preserve\">x</t></is></c></row>"))
    }

    func testWritesIntegralNumbersWithoutFraction() throws {
        let out = try apply(sheet("<row r=\"1\"><c r=\"A1\"/></row>"), ["A1": .number(2027)])
        XCTAssertEqual(out, sheet("<row r=\"1\"><c r=\"A1\"><v>2027</v></c></row>"))
    }

    func testReplacesSharedStringWithInlineText() throws {
        let xml = sheet("<row r=\"1\"><c r=\"A1\" t=\"s\" s=\"2\"><v>4</v></c></row>")
        let out = try apply(xml, ["A1": .text("Urlaub & mehr")])
        XCTAssertEqual(out, sheet("<row r=\"1\"><c r=\"A1\" s=\"2\" t=\"inlineStr\"><is><t xml:space=\"preserve\">Urlaub &amp; mehr</t></is></c></row>"))
    }

    func testInsertsCellInColumnOrder() throws {
        let xml = sheet("<row r=\"2\"><c r=\"A2\"><v>1</v></c><c r=\"D2\"><v>4</v></c></row>")
        let out = try apply(xml, ["C2": .number(3), "F2": .number(6)])
        XCTAssertEqual(out, sheet("<row r=\"2\"><c r=\"A2\"><v>1</v></c><c r=\"C2\"><v>3</v></c><c r=\"D2\"><v>4</v></c><c r=\"F2\"><v>6</v></c></row>"))
    }

    func testInsertsRowInRowOrder() throws {
        let xml = sheet("<row r=\"1\"><c r=\"A1\"/></row><row r=\"5\"><c r=\"A5\"/></row>")
        let out = try apply(xml, ["B3": .number(1), "B4": .number(2), "A9": .number(3)])
        XCTAssertEqual(out, sheet("<row r=\"1\"><c r=\"A1\"/></row><row r=\"3\"><c r=\"B3\"><v>1</v></c></row><row r=\"4\"><c r=\"B4\"><v>2</v></c></row><row r=\"5\"><c r=\"A5\"/></row><row r=\"9\"><c r=\"A9\"><v>3</v></c></row>"))
    }

    func testExpandsSelfClosingRowAndSheetData() throws {
        let rowXML = sheet("<row r=\"2\" ht=\"20\" customHeight=\"1\"/>")
        XCTAssertEqual(try apply(rowXML, ["B2": .number(1)]),
                       sheet("<row r=\"2\" ht=\"20\" customHeight=\"1\"><c r=\"B2\"><v>1</v></c></row>"))
        let emptyXML = "<worksheet \(ns)><sheetData /></worksheet>"
        XCTAssertEqual(try apply(emptyXML, ["B2": .number(1)]),
                       "<worksheet \(ns)><sheetData ><row r=\"2\"><c r=\"B2\"><v>1</v></c></row></sheetData></worksheet>")
    }

    func testNewCellInheritsCustomRowStyle() throws {
        let head = "<cols><col min=\"1\" max=\"5\" style=\"9\"/></cols>"
        let xml = sheet("<row r=\"3\" s=\"4\" customFormat=\"1\"><c r=\"A3\"/></row>", head: head)
        let out = try apply(xml, ["B3": .number(1)])
        XCTAssertEqual(out, sheet("<row r=\"3\" s=\"4\" customFormat=\"1\"><c r=\"A3\"/><c r=\"B3\" s=\"4\"><v>1</v></c></row>", head: head))
    }

    func testNewCellInheritsColumnStyle() throws {
        let head = "<cols><col min=\"1\" max=\"1\" width=\"5\"/><col min=\"2\" max=\"3\" style=\"9\"/></cols>"
        let xml = sheet("<row r=\"3\" s=\"4\"><c r=\"A3\"/></row>", head: head)
        let out = try apply(xml, ["C3": .number(1), "D3": .number(2), "C8": .number(3)])
        XCTAssertEqual(out, sheet("<row r=\"3\" s=\"4\"><c r=\"A3\"/><c r=\"C3\" s=\"9\"><v>1</v></c><c r=\"D3\"><v>2</v></c></row><row r=\"8\"><c r=\"C8\" s=\"9\"><v>3</v></c></row>", head: head))
    }

    func testClearingKeepsStyle() throws {
        let xml = sheet("<row r=\"1\"><c r=\"A1\" s=\"3\" t=\"s\"><v>0</v></c><c r=\"B1\" s=\"5\" t=\"inlineStr\"><is><t>x</t></is></c></row>")
        let out = try apply(xml, ["A1": .empty, "B1": .empty])
        XCTAssertEqual(out, sheet("<row r=\"1\"><c r=\"A1\" s=\"3\"/><c r=\"B1\" s=\"5\"/></row>"))
    }

    func testClearingMissingCellIsNoOp() throws {
        let xml = sheet("<row r=\"1\"><c r=\"A1\"/></row>", head: "<dimension ref=\"A1\"/>")
        XCTAssertEqual(try apply(xml, ["C1": .empty, "D7": .empty]), xml)
    }

    func testKeepsExtLstChild() throws {
        let xml = sheet("<row r=\"1\"><c r=\"A1\" s=\"1\"><v>2</v><extLst><ext uri=\"u\"/></extLst></c></row>")
        XCTAssertEqual(try apply(xml, ["A1": .text("a")]),
                       sheet("<row r=\"1\"><c r=\"A1\" s=\"1\" t=\"inlineStr\"><is><t xml:space=\"preserve\">a</t></is><extLst><ext uri=\"u\"/></extLst></c></row>"))
        XCTAssertEqual(try apply(xml, ["A1": .empty]),
                       sheet("<row r=\"1\"><c r=\"A1\" s=\"1\"><extLst><ext uri=\"u\"/></extLst></c></row>"))
    }

    func testPrefixedWorksheet() throws {
        let xml = "<x:worksheet xmlns:x=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><x:sheetData><x:row r=\"1\"><x:c r=\"A1\"/></x:row></x:sheetData></x:worksheet>"
        let out = try apply(xml, ["A1": .number(1), "B1": .text("t"), "A2": .number(2)])
        XCTAssertEqual(out, "<x:worksheet xmlns:x=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><x:sheetData><x:row r=\"1\"><x:c r=\"A1\"><x:v>1</x:v></x:c><x:c r=\"B1\" t=\"inlineStr\"><x:is><x:t xml:space=\"preserve\">t</x:t></x:is></x:c></x:row><x:row r=\"2\"><x:c r=\"A2\"><x:v>2</x:v></x:c></x:row></x:sheetData></x:worksheet>")
        let empty = "<x:worksheet xmlns:x=\"m\"><x:sheetData/></x:worksheet>"
        XCTAssertEqual(try apply(empty, ["A1": .number(1)]),
                       "<x:worksheet xmlns:x=\"m\"><x:sheetData><x:row r=\"1\"><x:c r=\"A1\"><x:v>1</x:v></x:c></x:row></x:sheetData></x:worksheet>")
    }

    func testRefusesOwnFormula() {
        assertFormulaRefused(sheet("<row r=\"1\"><c r=\"A1\"><f>B1*2</f><v>4</v></c></row>"), "A1")
    }

    func testRefusesSharedFollower() {
        let xml = sheet("<row r=\"1\"><c r=\"A1\"><f t=\"shared\" ref=\"A1:A2\" si=\"0\">B1</f><v>1</v></c></row><row r=\"2\"><c r=\"A2\"><f t=\"shared\" si=\"0\"/><v>1</v></c></row>")
        assertFormulaRefused(xml, "A2")
    }

    func testRefusesArrayRange() throws {
        let xml = sheet("<row r=\"5\"><c r=\"H5\"><f t=\"array\" ref=\"H5:H35\">A5:A35*2</f><v>0</v></c></row>")
        assertFormulaRefused(xml, "H9")
        let formulas = try SheetXMLPatcher(xml: xml).formulaCells()
        XCTAssertTrue(formulas.contains(ref("H5")))
        XCTAssertTrue(formulas.contains(ref("H35")))
        XCTAssertFalse(formulas.contains(ref("H36")))
        XCTAssertFalse(formulas.contains(ref("G9")))
    }

    func testHugeArrayRangeIsCheckedWithoutExpanding() throws {
        let xml = sheet("<row r=\"1\"><c r=\"A1\"><f t=\"array\" ref=\"A1:XFD1048576\">1</f><v>1</v></c></row>")
        let begin = Date()
        assertFormulaRefused(xml, "C5")
        let formulas = try SheetXMLPatcher(xml: xml).formulaCells()
        XCTAssertTrue(formulas.contains(ref("XFD1048576")))
        XCTAssertLessThan(Date().timeIntervalSince(begin), 1.0)
    }

    func testWidensDimension() throws {
        let xml = sheet("<row r=\"2\"><c r=\"B2\"/></row>", head: "<dimension ref=\"B2:C4\"/>")
        XCTAssertEqual(try apply(xml, ["C3": .number(1)]),
                       sheet("<row r=\"2\"><c r=\"B2\"/></row><row r=\"3\"><c r=\"C3\"><v>1</v></c></row>", head: "<dimension ref=\"B2:C4\"/>"))
        XCTAssertEqual(try apply(xml, ["A7": .number(1)]),
                       sheet("<row r=\"2\"><c r=\"B2\"/></row><row r=\"7\"><c r=\"A7\"><v>1</v></c></row>", head: "<dimension ref=\"A2:C7\"/>"))
    }

    func testReportsTruncatedCells() throws {
        let xml = sheet("")
        let result = try SheetXMLPatcher(xml: xml).applying([ref("B1"): .text(String(repeating: "a", count: 40_000)), ref("A1"): .text("ok")])
        XCTAssertEqual(result.truncatedCells, [ref("B1")])
    }

    func testTextRoundTripsThroughPatcher() throws {
        let text = "Zeile1\r\nZeile2 <&> \"_x0041_\" \u{1} ä 😀 "
        let out = try apply(sheet(""), ["A1": .text(text)])
        let open = try XCTUnwrap(out.range(of: "<t xml:space=\"preserve\">"))
        let close = try XCTUnwrap(out.range(of: "</t>"))
        let inner = out[open.upperBound..<close.lowerBound]
        XCTAssertEqual(SpreadsheetText.decode(try XMLTagScanner.unescape(inner)), text)
    }

    func testRejectsUnsupportedXML() {
        for bad in ["<other/>", "<worksheet \(ns)></worksheet>", "<worksheet \(ns)><sheetData><row r=\"2\"/><row r=\"1\"/></sheetData></worksheet>", "<worksheet \(ns)><sheetData><row r=\"1\"></sheetData></worksheet>"] {
            XCTAssertThrowsError(try SheetXMLPatcher(xml: bad), bad) {
                guard case .unsupportedXML = $0 as? TemplateExportError else { return XCTFail("\($0)") }
            }
        }
        XCTAssertThrowsError(try apply(sheet(""), ["A1": .number(.nan)]))
    }

    func testBytesOutsideEditsUnchanged() throws {
        let prefix = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<worksheet \(ns) xmlns:r='rel'>\n  <sheetPr><pageSetUpPr fitToPage=\"1\"/></sheetPr>\n  <dimension ref='A1:D3' />\n  <!-- keep <c r=\"Z9\"/> -->\n  <sheetViews><sheetView workbookViewId=\"0\"/></sheetViews>\n  <sheetData>\n"
        let row1 = "    <row r=\"1\" spans=\"1:4\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\" s='3'  /></row>\n"
        let row2 = "    <row r=\"2\" spans=\"1:4\" x14ac:dyDescent=\"0.25\"><c r=\"A2\"><f>B2+1</f><v>3</v></c>\n      <c r=\"D2\" s=\"2\"><v>9</v></c></row>\n"
        let indent = "  "
        let suffix = "</sheetData>\n  <mergeCells count=\"1\"><mergeCell ref=\"A3:B3\"/></mergeCells>\n  <pageMargins left=\"0.7\" right=\"0.7\" top=\"0.78\" bottom=\"0.78\" header=\"0.3\" footer=\"0.3\"/>\n</worksheet>"
        let xml = prefix + row1 + row2 + indent + suffix
        let out = try apply(xml, ["B1": .number(1.25), "C2": .text("x"), "E4": .number(5)])

        let expectedPrefix = prefix.replacingOccurrences(of: "<dimension ref='A1:D3' />", with: "<dimension ref=\"A1:E4\" />")
        let expectedRow1 = "    <row r=\"1\" spans=\"1:4\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\" s='3'  ><v>1.25</v></c></row>\n"
        let expectedRow2 = "    <row r=\"2\" spans=\"1:4\" x14ac:dyDescent=\"0.25\"><c r=\"A2\"><f>B2+1</f><v>3</v></c>\n      <c r=\"C2\" t=\"inlineStr\"><is><t xml:space=\"preserve\">x</t></is></c><c r=\"D2\" s=\"2\"><v>9</v></c></row>\n"
        let newRow = "<row r=\"4\"><c r=\"E4\"><v>5</v></c></row>"
        XCTAssertEqual(out, expectedPrefix + expectedRow1 + expectedRow2 + indent + newRow + suffix)
        XCTAssertTrue(out.hasSuffix(suffix))
        XCTAssertTrue(out.hasPrefix(String(prefix[..<prefix.range(of: "<dimension")!.lowerBound])))
    }
}
