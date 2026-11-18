import XCTest
@testable import TokiCore

final class WorkbookIndexTests: XCTestCase {
    private let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""

    private func sheet(_ body: String, cols: String = "", after: String = "") -> TestSheet {
        TestSheet(name: "Zeit", xml: "<worksheet \(ns)>\(cols)<sheetData>\(body)</sheetData>\(after)</worksheet>")
    }

    private func styles(numFmts: String = "", xfs: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <styleSheet \(ns)>\(numFmts)<cellXfs count="3">\(xfs)</cellXfs></styleSheet>
        """
    }

    private func index(_ data: Data) throws -> WorkbookIndex {
        try WorkbookIndex(archive: XlsxArchive(data: data))
    }

    private func ref(_ a1: String) -> CellReference { try! CellReference(a1) }

    func testSheetNamesKeepWorkbookOrder() throws {
        let data = TestWorkbook.make(sheets: [
            TestSheet(name: "Übersicht", xml: sheet("").xml), TestSheet(name: "Zeit", xml: sheet("").xml),
        ])
        let wb = try index(data)
        XCTAssertEqual(wb.sheetNames, ["Übersicht", "Zeit"])
        XCTAssertEqual(wb.workbookPath, "xl/workbook.xml")
        XCTAssertEqual(try wb.sheetPath("Zeit"), "xl/worksheets/sheet2.xml")
    }

    func testAbsoluteRelationshipTarget() throws {
        let archive = try XlsxArchive(data: TestWorkbook.make(sheets: [sheet(""), TestSheet(name: "B", xml: sheet("").xml)]))
        let rels = try archive.partString("xl/_rels/workbook.xml.rels")
            .replacingOccurrences(of: "Target=\"worksheets/sheet2.xml\"", with: "Target=\"/xl/worksheets/sheet2.xml\"")
        let patched = archive.replacing(["xl/_rels/workbook.xml.rels": Data(rels.utf8)])
        XCTAssertEqual(try WorkbookIndex(archive: patched).sheetPath("B"), "xl/worksheets/sheet2.xml")
    }

    func testWorkbookUnderNonXlPath() throws {
        let archive = try XlsxArchive(data: TestWorkbook.make(
            sheets: [sheet("<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>hi</t></is></c></row>")]))
        let workbook = try archive.partString("xl/workbook.xml")
        let rels = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"../xl/worksheets/sheet1.xml\"/></Relationships>"
        let root = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"/wb/book.xml\"/></Relationships>"
        let moved = archive.replacing([
            "_rels/.rels": Data(root.utf8), "wb/book.xml": Data(workbook.utf8), "wb/_rels/book.xml.rels": Data(rels.utf8),
        ])
        let wb = try WorkbookIndex(archive: moved)
        XCTAssertEqual(wb.workbookPath, "wb/book.xml")
        XCTAssertEqual(try wb.sheetPath("Zeit"), "xl/worksheets/sheet1.xml")
        XCTAssertEqual(try wb.cellText(sheet: "Zeit", at: ref("A1")), "hi")
    }

    func testUnknownSheetThrowsMissingSheet() throws {
        let wb = try index(TestWorkbook.make(sheets: [sheet("")]))
        XCTAssertThrowsError(try wb.sheetPath("Nope")) { XCTAssertEqual($0 as? TemplateExportError, .missingSheet("Nope")) }
        XCTAssertThrowsError(try wb.cellText(sheet: "Nope", at: ref("A1")))
    }

    func testCellTextsReadsWindowInOnePass() throws {
        let body = """
        <row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t>in</t></is></c><c r="Z1"><v>9</v></c></row>\
        <row r="3"><c t="s"><v>1</v></c><c><v>2</v></c></row><row r="30"><c r="A30"><v>1</v></c></row>
        """
        let wb = try index(TestWorkbook.make(sheets: [sheet(body)], sharedStrings: ["eins", "zwei"]))
        let texts = try wb.cellTexts(sheet: "Zeit", rows: 1...20, columns: 1...3)
        XCTAssertEqual(texts, [ref("A1"): "eins", ref("C1"): "in", ref("A3"): "zwei", ref("B3"): "2"])
    }

    func testOverflowingRowNumberIsRejectedNotTrapped() throws {
        let body = "<row r=\"9223372036854775807\"><c r=\"A9223372036854775807\"><v>1</v></c></row><row><c><v>2</v></c></row>"
        let wb = try index(TestWorkbook.make(sheets: [sheet(body)]))
        for read in [{ _ = try wb.cellTexts(sheet: "Zeit", rows: 1...20, columns: 1...26) },
                     { _ = try wb.cellText(sheet: "Zeit", at: self.ref("A1")) },
                     { _ = try wb.isTimeFormatted(sheet: "Zeit", at: self.ref("B5")) }] {
            XCTAssertThrowsError(try read()) { XCTAssertTrue(($0 as? TemplateExportError).map { if case .unsupportedXML = $0 { return true } else { return false } } ?? false, "\($0)") }
        }
    }

    func testImplicitRowAndColumnBeyondLimitsAreRejected() throws {
        let rowLimit = "<row r=\"1048576\"><c><v>1</v></c></row><row><c><v>2</v></c></row>"
        let colLimit = "<row r=\"1\"><c r=\"XFD1\"><v>1</v></c><c><v>2</v></c></row>"
        for body in [rowLimit, colLimit] {
            let wb = try index(TestWorkbook.make(sheets: [sheet(body)]))
            XCTAssertThrowsError(try wb.cellTexts(sheet: "Zeit", rows: 1...2_000_000, columns: 1...20_000)) {
                if case .unsupportedXML = $0 as? TemplateExportError ?? .missingPart("") { return }
                XCTFail("\($0)")
            }
        }
    }

    func testOutOfRangeStyleIndexDoesNotCrash() throws {
        let body = "<row r=\"1\"><c r=\"A1\" s=\"99999\"><v>1</v></c><c r=\"B1\" s=\"-3\"/></row>"
        let wb = try index(TestWorkbook.make(sheets: [sheet(body, after: "<sheetProtection sheet=\"1\"/>")]))
        XCTAssertFalse(try wb.isTimeFormatted(sheet: "Zeit", at: ref("A1")))
        XCTAssertFalse(try wb.isTimeFormatted(sheet: "Zeit", at: ref("B1")))
        XCTAssertTrue(try wb.isLocked(sheet: "Zeit", at: ref("A1")))
        XCTAssertTrue(try wb.isLocked(sheet: "Zeit", at: ref("B1")))
        XCTAssertEqual(try wb.lockedCells(sheet: "Zeit", among: [ref("A1"), ref("B1")]), [ref("A1"), ref("B1")])
    }

    func testCellTextKinds() throws {
        let body = """
        <row r="1"><c r="A1" t="s"><v>1</v></c><c r="B1" t="inlineStr"><is><r><t>ab</t></r><r><t>c &amp; d</t></r></is></c><c r="C1" t="str"><f>A1</f><v>x</v></c><c r="D1"><v>0.5</v></c><c r="E1"/></row>
        """
        let wb = try index(TestWorkbook.make(sheets: [sheet(body)], sharedStrings: ["eins", "zwei <2>"]))
        XCTAssertEqual(try wb.cellText(sheet: "Zeit", at: ref("A1")), "zwei <2>")
        XCTAssertEqual(try wb.cellText(sheet: "Zeit", at: ref("B1")), "abc & d")
        XCTAssertEqual(try wb.cellText(sheet: "Zeit", at: ref("C1")), "x")
        XCTAssertEqual(try wb.cellText(sheet: "Zeit", at: ref("D1")), "0.5")
        XCTAssertNil(try wb.cellText(sheet: "Zeit", at: ref("E1")))
        XCTAssertNil(try wb.cellText(sheet: "Zeit", at: ref("Z9")))
    }

    func testTimeFormats() throws {
        let st = styles(numFmts: "<numFmts count=\"2\"><numFmt numFmtId=\"164\" formatCode=\"[h]:mm\"/><numFmt numFmtId=\"165\" formatCode=\"0.00\"/></numFmts>",
                        xfs: "<xf numFmtId=\"20\"/><xf numFmtId=\"164\"/><xf numFmtId=\"165\"/>")
        let body = "<row r=\"1\"><c r=\"A1\" s=\"0\"/><c r=\"B1\" s=\"1\"/><c r=\"C1\" s=\"2\"/></row>"
        let wb = try index(TestWorkbook.make(sheets: [sheet(body)], styles: st))
        XCTAssertTrue(try wb.isTimeFormatted(sheet: "Zeit", at: ref("A1")))
        XCTAssertTrue(try wb.isTimeFormatted(sheet: "Zeit", at: ref("B1")))
        XCTAssertFalse(try wb.isTimeFormatted(sheet: "Zeit", at: ref("C1")))
    }

    func testTimeCodeParsing() {
        XCTAssertTrue(WorkbookStyles.isTimeCode("hh:mm"))
        XCTAssertTrue(WorkbookStyles.isTimeCode("[Red]h:mm;[Blue]-h:mm"))
        XCTAssertFalse(WorkbookStyles.isTimeCode("0.00\" h min\""))
        XCTAssertFalse(WorkbookStyles.isTimeCode("[Red]0.00"))
        XCTAssertFalse(WorkbookStyles.isTimeCode("dd.mm.yyyy"))
    }

    func testStyleViaColumnAndRow() throws {
        let st = styles(xfs: "<xf numFmtId=\"0\"/><xf numFmtId=\"20\"/><xf numFmtId=\"0\"/>")
        let body = "<row r=\"1\"/><row r=\"2\" s=\"1\" customFormat=\"1\"/><row r=\"3\" s=\"1\"/>"
        let cols = "<cols><col min=\"7\" max=\"7\" width=\"9\" style=\"1\"/></cols>"
        let wb = try index(TestWorkbook.make(sheets: [sheet(body, cols: cols)], styles: st))
        XCTAssertTrue(try wb.isTimeFormatted(sheet: "Zeit", at: ref("G1")))
        XCTAssertFalse(try wb.isTimeFormatted(sheet: "Zeit", at: ref("H1")))
        XCTAssertTrue(try wb.isTimeFormatted(sheet: "Zeit", at: ref("H2")))
        XCTAssertFalse(try wb.isTimeFormatted(sheet: "Zeit", at: ref("H3")))
        XCTAssertFalse(try wb.isTimeFormatted(sheet: "Zeit", at: ref("A20")))
    }

    func testLockedRules() throws {
        let st = styles(xfs: "<xf numFmtId=\"0\"/><xf numFmtId=\"0\"><protection locked=\"0\"/></xf><xf numFmtId=\"0\"><protection locked=\"1\"/></xf>")
        let body = "<row r=\"1\"><c r=\"A1\"/><c r=\"B1\" s=\"1\"/><c r=\"C1\" s=\"2\"/></row>"
        let protected = try index(TestWorkbook.make(
            sheets: [sheet(body, after: "<sheetProtection sheet=\"1\" objects=\"1\"/>")], styles: st))
        XCTAssertTrue(try protected.isLocked(sheet: "Zeit", at: ref("A1")))
        XCTAssertFalse(try protected.isLocked(sheet: "Zeit", at: ref("B1")))
        XCTAssertTrue(try protected.isLocked(sheet: "Zeit", at: ref("C1")))
        XCTAssertTrue(try protected.isLocked(sheet: "Zeit", at: ref("Q9")))
        let open = try index(TestWorkbook.make(sheets: [sheet(body)], styles: st))
        XCTAssertFalse(try open.isLocked(sheet: "Zeit", at: ref("A1")))
        let off = try index(TestWorkbook.make(
            sheets: [sheet(body, after: "<sheetProtection sheet=\"0\"/>")], styles: st))
        XCTAssertFalse(try off.isLocked(sheet: "Zeit", at: ref("A1")))
    }

    func testListValidation() throws {
        let dv = """
        <dataValidations count="3"><dataValidation type="list" sqref="G5:G35 H5"><formula1>"Urlaub,Krank"</formula1></dataValidation><dataValidation type="list" sqref="J5"><formula1>$Z$1:$Z$3</formula1></dataValidation><dataValidation type="list" sqref="K5"><formula1>&quot;A,B&quot;</formula1></dataValidation></dataValidations>
        """
        let wb = try index(TestWorkbook.make(sheets: [sheet("", after: dv)]))
        XCTAssertEqual(try wb.listValidation(sheet: "Zeit", at: ref("G5")), ["Urlaub", "Krank"])
        XCTAssertEqual(try wb.listValidation(sheet: "Zeit", at: ref("G35")), ["Urlaub", "Krank"])
        XCTAssertEqual(try wb.listValidation(sheet: "Zeit", at: ref("H5")), ["Urlaub", "Krank"])
        XCTAssertNil(try wb.listValidation(sheet: "Zeit", at: ref("G36")))
        XCTAssertNil(try wb.listValidation(sheet: "Zeit", at: ref("J5")))
        XCTAssertEqual(try wb.listValidation(sheet: "Zeit", at: ref("K5")), ["A", "B"])
    }

    func testUnparseableSqrefIsSkipped() throws {
        let dv = """
        <dataValidations count="2"><dataValidation type="list" sqref="A:A G5"><formula1>"X,Y"</formula1></dataValidation><dataValidation type="list" sqref="1:3"><formula1>"Z"</formula1></dataValidation></dataValidations>
        """
        let wb = try index(TestWorkbook.make(sheets: [sheet("", after: dv)]))
        XCTAssertEqual(try wb.listValidation(sheet: "Zeit", at: ref("G5")), ["X", "Y"])
        XCTAssertNil(try wb.listValidation(sheet: "Zeit", at: ref("A2")))
    }

    func testNonLiteralValidationDoesNotHideLaterLiteralList() throws {
        let dv = """
        <dataValidations count="2"><dataValidation type="list" sqref="G5:G35"><formula1>$Z$1:$Z$3</formula1></dataValidation><dataValidation type="list" sqref="G5"><formula1>"Urlaub,Krank"</formula1></dataValidation></dataValidations>
        """
        let wb = try index(TestWorkbook.make(sheets: [sheet("", after: dv)]))
        XCTAssertEqual(try wb.listValidation(sheet: "Zeit", at: ref("G5")), ["Urlaub", "Krank"])
        XCTAssertNil(try wb.listValidation(sheet: "Zeit", at: ref("G6")))
    }

    func testFormulaCellsDelegates() throws {
        let body = "<row r=\"1\"><c r=\"A1\"><f>1+1</f><v>2</v></c><c r=\"B1\"><v>1</v></c></row>"
        let wb = try index(TestWorkbook.make(sheets: [sheet(body)]))
        let formulas = try wb.formulaCells(sheet: "Zeit")
        XCTAssertTrue(formulas.contains(ref("A1")))
        XCTAssertFalse(formulas.contains(ref("B1")))
    }

    // MARK: - calcPr

    private func force(_ extras: String) -> String {
        let xml = "<workbook xmlns=\"x\"><sheets><sheet name=\"A\"/></sheets>\(extras)</workbook>"
        return WorkbookIndex.forcingFullCalcOnLoad(xml)
    }

    func testCalcPrInsertedAfterSheets() {
        XCTAssertEqual(force(""), "<workbook xmlns=\"x\"><sheets><sheet name=\"A\"/></sheets><calcPr fullCalcOnLoad=\"1\"/></workbook>")
    }

    func testCalcPrInsertedAfterDefinedNames() {
        XCTAssertEqual(force("<definedNames><definedName name=\"n\">A!$A$1</definedName></definedNames>"),
                       "<workbook xmlns=\"x\"><sheets><sheet name=\"A\"/></sheets><definedNames><definedName name=\"n\">A!$A$1</definedName></definedNames><calcPr fullCalcOnLoad=\"1\"/></workbook>")
    }

    func testCalcPrExistingGetsAttribute() {
        XCTAssertTrue(force("<calcPr calcId=\"191029\"/>").hasSuffix("<calcPr calcId=\"191029\" fullCalcOnLoad=\"1\"/></workbook>"))
        XCTAssertTrue(force("<calcPr calcId=\"1\" />").hasSuffix("<calcPr calcId=\"1\" fullCalcOnLoad=\"1\" /></workbook>"))
    }

    func testCalcPrZeroIsReplacedAndModeKept() {
        XCTAssertTrue(force("<calcPr fullCalcOnLoad=\"0\"/>").hasSuffix("<calcPr fullCalcOnLoad=\"1\"/></workbook>"))
        XCTAssertTrue(force("<calcPr calcMode=\"manual\"/>").hasSuffix("<calcPr calcMode=\"manual\" fullCalcOnLoad=\"1\"/></workbook>"))
    }

    func testCalcPrKeepsNamespacePrefix() {
        let xml = "<x:workbook xmlns:x=\"x\"><x:sheets/></x:workbook>"
        XCTAssertEqual(WorkbookIndex.forcingFullCalcOnLoad(xml),
                       "<x:workbook xmlns:x=\"x\"><x:sheets/><x:calcPr fullCalcOnLoad=\"1\"/></x:workbook>")
    }
}
