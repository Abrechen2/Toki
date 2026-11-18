import XCTest
@testable import TokiCore

final class CellReferenceTests: XCTestCase {
    func testParsesSimpleReference() throws {
        let ref = try CellReference("C5")
        XCTAssertEqual(ref.column, 3)
        XCTAssertEqual(ref.row, 5)
    }

    func testParsesTwoLetterColumn() throws {
        let ref = try CellReference("AA10")
        XCTAssertEqual(ref.column, 27)
        XCTAssertEqual(ref.row, 10)
    }

    func testFormatsA1() throws {
        XCTAssertEqual(try CellReference(column: 28, row: 1).a1, "AB1")
        XCTAssertEqual(try CellReference(column: 16_384, row: 1_048_576).a1, "XFD1048576")
    }

    func testRejectsInvalidReferences() {
        for bad in ["XFE1", "A0", "5C", "", "A1048577", "C", "C5x", "A05"] {
            XCTAssertThrowsError(try CellReference(bad), bad) {
                XCTAssertEqual($0 as? TemplateExportError, .invalidCellReference(bad))
            }
        }
        XCTAssertThrowsError(try CellReference(column: 0, row: 1))
        XCTAssertThrowsError(try CellReference(column: 1, row: 1_048_577))
    }

    func testCodableUsesA1String() throws {
        let ref = try CellReference("H35")
        let data = try JSONEncoder().encode([ref])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "[\"H35\"]")
        XCTAssertEqual(try JSONDecoder().decode([CellReference].self, from: data), [ref])
        XCTAssertThrowsError(try JSONDecoder().decode([CellReference].self, from: Data("[\"A0\"]".utf8)))
    }
}
