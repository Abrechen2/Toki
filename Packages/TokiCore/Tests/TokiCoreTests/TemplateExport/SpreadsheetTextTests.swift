import XCTest
@testable import TokiCore

final class SpreadsheetTextTests: XCTestCase {
    private func roundTrip(_ s: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoded = SpreadsheetText.encode(s)
        XCTAssertFalse(encoded.truncated, file: file, line: line)
        let decoded = SpreadsheetText.decode(try XMLTagScanner.unescape(encoded.xml[...]))
        XCTAssertEqual(decoded, s, file: file, line: line)
    }

    func testEscapesXMLSpecialCharacters() throws {
        XCTAssertEqual(SpreadsheetText.encode("a<b & \"c\" >").xml, "a&lt;b &amp; &quot;c&quot; &gt;")
        try roundTrip("a<b & \"c\" >")
    }

    func testEscapesLiteralEscapeSequence() throws {
        XCTAssertEqual(SpreadsheetText.encode("_x0041_").xml, "_x005F_x0041_")
        XCTAssertEqual(SpreadsheetText.decode("_x005F_x0041_"), "_x0041_")
        XCTAssertEqual(SpreadsheetText.decode("_x0041_"), "A")
        try roundTrip("_x0041_ and _xabcd_")
    }

    func testEncodesControlCharacters() throws {
        XCTAssertEqual(SpreadsheetText.encode("\u{1}").xml, "_x0001_")
        XCTAssertEqual(SpreadsheetText.encode("a\r\nb\tc").xml, "a_x000D_\nb\tc")
        try roundTrip("\u{1}")
        try roundTrip("a\r\nb")
    }

    func testRoundTripsNewlinesAndUnicode() throws {
        try roundTrip("Zeile1\nZeile2")
        try roundTrip("ä 😀 ")
    }

    func testTruncatesToMaxLength() {
        let encoded = SpreadsheetText.encode(String(repeating: "a", count: 40_000))
        XCTAssertTrue(encoded.truncated)
        XCTAssertEqual(encoded.xml.count, 32_767)
        XCTAssertFalse(SpreadsheetText.encode(String(repeating: "a", count: 32_767)).truncated)
    }

    func testTruncationDoesNotSplitCharacters() {
        let encoded = SpreadsheetText.encode(String(repeating: "a", count: 32_766) + "😀")
        XCTAssertTrue(encoded.truncated)
        XCTAssertEqual(encoded.xml, String(repeating: "a", count: 32_766))
    }
}
