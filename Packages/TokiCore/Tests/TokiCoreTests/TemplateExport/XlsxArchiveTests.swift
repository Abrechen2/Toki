import XCTest
import ZIPFoundation
@testable import TokiCore

final class XlsxArchiveTests: XCTestCase {
    private let sheet = TestSheet(name: "Zeit", xml: "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData/></worksheet>")

    private func sample() -> Data {
        TestWorkbook.make(sheets: [sheet], sharedStrings: ["a", "b"])
    }

    func testRoundTripKeepsAllParts() throws {
        let original = try XlsxArchive(data: sample())
        let reopened = try XlsxArchive(data: try original.data())
        XCTAssertEqual(reopened.partPaths, original.partPaths)
        XCTAssertTrue(original.partPaths.contains("xl/worksheets/sheet1.xml"))
        for path in original.partPaths {
            XCTAssertEqual(try reopened.part(path), try original.part(path), path)
        }
    }

    func testReplacingChangesOnlyGivenParts() throws {
        let original = try XlsxArchive(data: sample())
        let new = Data("<changed/>".utf8)
        let changed = original.replacing(["xl/worksheets/sheet1.xml": new])
        let reopened = try XlsxArchive(data: try changed.data())
        XCTAssertEqual(reopened.partPaths, original.partPaths)
        for path in original.partPaths {
            let expected = path == "xl/worksheets/sheet1.xml" ? new : try original.part(path)
            XCTAssertEqual(try reopened.part(path), expected, path)
        }
        XCTAssertEqual(try reopened.partString("xl/worksheets/sheet1.xml"), "<changed/>")
    }

    func testRejectsNonZip() {
        XCTAssertThrowsError(try XlsxArchive(data: Data("hello".utf8))) {
            XCTAssertEqual($0 as? TemplateExportError, .notAnXlsx)
        }
    }

    func testRejectsZipWithoutSpreadsheetContentType() throws {
        let archive = try XCTUnwrap(Archive(accessMode: .create))
        let bytes = Data("hi".utf8)
        try archive.addEntry(with: "a.txt", type: .file, uncompressedSize: Int64(bytes.count)) { pos, size in
            bytes.subdata(in: Int(pos)..<Int(pos) + size)
        }
        XCTAssertThrowsError(try XlsxArchive(data: try XCTUnwrap(archive.data))) {
            XCTAssertEqual($0 as? TemplateExportError, .notAnXlsx)
        }
    }

    func testRejectsEncrypted() {
        let header = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(repeating: 0, count: 64)
        XCTAssertThrowsError(try XlsxArchive(data: header)) {
            XCTAssertEqual($0 as? TemplateExportError, .encrypted)
        }
    }

    func testMissingPartThrows() throws {
        let archive = try XlsxArchive(data: sample())
        XCTAssertThrowsError(try archive.part("xl/nope.xml")) {
            XCTAssertEqual($0 as? TemplateExportError, .missingPart("xl/nope.xml"))
        }
    }

    func testPreservesCompressionPerPart() throws {
        let archive = try XCTUnwrap(Archive(accessMode: .create))
        let ct = Data("""
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/></Types>
        """.utf8)
        let stored = Data("stored".utf8)
        for (name, bytes, method) in [("[Content_Types].xml", ct, CompressionMethod.deflate), ("raw.bin", stored, .none)] {
            try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(bytes.count), compressionMethod: method) { pos, size in
                bytes.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }
        let out = try XlsxArchive(data: try XCTUnwrap(archive.data)).data()
        let reread = try XCTUnwrap(Archive(data: out, accessMode: .read))
        var methods: [String: Bool] = [:]
        for entry in reread { methods[entry.path] = entry.isCompressed }
        XCTAssertEqual(methods["[Content_Types].xml"], true)
        XCTAssertEqual(methods["raw.bin"], false)
    }

    func testReplacingAppendsUnknownPath() throws {
        let original = try XlsxArchive(data: sample())
        let added = original.replacing(["xl/extra.xml": Data("<x/>".utf8)])
        XCTAssertEqual(added.partPaths, original.partPaths + ["xl/extra.xml"])
        XCTAssertEqual(try added.partString("xl/extra.xml"), "<x/>")
    }

    func testRejectsTooManyEntries() throws {
        let data = TestWorkbook.make(sheets: [sheet])
        XCTAssertNoThrow(try XlsxArchive(data: data, limits: .init(maxEntries: 100, maxTotalBytes: 1 << 20)))
        XCTAssertThrowsError(try XlsxArchive(data: data, limits: .init(maxEntries: 2, maxTotalBytes: 1 << 20))) {
            XCTAssertEqual($0 as? TemplateExportError, .tooLarge)
        }
    }

    func testRejectsOversizedContent() throws {
        let zeros = Data(repeating: 0, count: 1_000_000)
        let archive = try XCTUnwrap(Archive(accessMode: .create))
        try archive.addEntry(with: "[Content_Types].xml", type: .file, uncompressedSize: Int64(zeros.count), compressionMethod: .deflate) { pos, size in
            zeros.subdata(in: Int(pos)..<Int(pos) + size)
        }
        let bomb = try XCTUnwrap(archive.data)
        XCTAssertLessThan(bomb.count, 10_000)
        XCTAssertThrowsError(try XlsxArchive(data: bomb, limits: .init(maxEntries: 100, maxTotalBytes: 100_000))) {
            XCTAssertEqual($0 as? TemplateExportError, .tooLarge)
        }
    }
}
