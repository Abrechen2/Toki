import XCTest
@testable import TokiCore

final class XMLTagScannerTests: XCTestCase {
    func testIgnoresCommentsCDATAAndProcessingInstructions() throws {
        let xml = "<?xml version=\"1.0\"?><a><!-- <c r=\"A1\"> --><![CDATA[<c r=\"B1\">]]>text<b/></a>"
        let tags = try XMLTagScanner(xml).tags(in: nil)
        XCTAssertEqual(tags.map(\.localName), ["a", "b", "a"])
        XCTAssertEqual(tags.map(\.kind), [.open, .selfClosing, .close])
    }

    func testReadsSingleQuotedAttributes() throws {
        let tags = try XMLTagScanner("<c r='C5' s=\"7\"/>").tags(in: nil)
        XCTAssertEqual(tags.first?.attributes, ["r": "C5", "s": "7"])
    }

    func testSplitsPrefix() throws {
        let tag = try XCTUnwrap(XMLTagScanner("<x:c r=\"A1\"></x:c>").tags(in: nil).first)
        XCTAssertEqual(tag.prefix, "x")
        XCTAssertEqual(tag.localName, "c")
        let plain = try XCTUnwrap(XMLTagScanner("<c/>").tags(in: nil).first)
        XCTAssertNil(plain.prefix)
    }

    func testDecodesEntitiesInAttributes() throws {
        let tag = try XCTUnwrap(XMLTagScanner("<a v=\"&lt;&amp;&gt;&quot;&apos;&#65;&#x42;\"/>").tags(in: nil).first)
        XCTAssertEqual(tag.attributes["v"], "<&>\"'AB")
    }

    func testRangesCoverWholeTag() throws {
        let xml = "ab<c r=\"A1\" >x</c>"
        let tags = try XMLTagScanner(xml).tags(in: nil)
        XCTAssertEqual(String(xml[tags[0].range]), "<c r=\"A1\" >")
        XCTAssertEqual(String(xml[tags[1].range]), "</c>")
        XCTAssertEqual(String(xml[tags[0].attributeRanges["r"]!]), " r=\"A1\"")
    }

    func testScansOnlyGivenRange() throws {
        let xml = "<a><b/><c/></a>"
        let start = xml.index(xml.startIndex, offsetBy: 3)
        let end = xml.index(start, offsetBy: 4)
        XCTAssertEqual(try XMLTagScanner(xml).tags(in: start..<end).map(\.localName), ["b"])
    }

    func testRejectsMalformedMarkup() {
        for bad in ["<a", "<a b=\"1></a>", "<a b></a>", "<!-- open", "<a v=\"&bogus;\"/>"] {
            XCTAssertThrowsError(try XMLTagScanner(bad).tags(in: nil), bad)
        }
    }
}
