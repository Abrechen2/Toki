import Foundation
import ZIPFoundation

/// An xlsx package held in memory as an ordered list of parts.
///
/// Parts keep their original order and compression (deflated stays deflated,
/// stored stays stored); replaced parts are written deflated.
public struct XlsxArchive: Sendable {
    private struct Part: Sendable {
        let path: String
        let data: Data
        let compressed: Bool
    }

    private static let oleMagic = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
    private static let workbookContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"

    /// Decompression limits guarding against zip bombs.
    struct Limits: Sendable {
        var maxEntries: Int
        var maxTotalBytes: Int
        static let `default` = Limits(maxEntries: 10_000, maxTotalBytes: 200 * 1024 * 1024)
    }

    private let parts: [Part]

    /// Opens an xlsx. Throws `.encrypted` for password-protected (OLE) files
    /// and `.notAnXlsx` for anything that is not a spreadsheet package.
    public init(data: Data) throws {
        try self.init(data: data, limits: .default)
    }

    init(data: Data, limits: Limits) throws {
        if data.starts(with: Self.oleMagic) { throw TemplateExportError.encrypted }
        let archive: Archive
        do { archive = try Archive(data: data, accessMode: .read, pathEncoding: nil) } catch { throw TemplateExportError.notAnXlsx }
        var parts: [Part] = []
        var entryCount = 0
        var totalBytes = 0
        for entry in archive {
            entryCount += 1
            if entryCount > limits.maxEntries { throw TemplateExportError.tooLarge }
            guard entry.type == .file else { continue }
            var bytes = Data()
            do {
                _ = try archive.extract(entry) { chunk in
                    totalBytes += chunk.count
                    if totalBytes > limits.maxTotalBytes { throw TemplateExportError.tooLarge }
                    bytes.append(chunk)
                }
            } catch let error as TemplateExportError {
                throw error
            } catch {
                throw TemplateExportError.notAnXlsx
            }
            parts.append(Part(path: entry.path, data: bytes, compressed: entry.isCompressed))
        }
        guard let types = parts.first(where: { $0.path == "[Content_Types].xml" }),
              Self.declaresWorkbook(types.data) else { throw TemplateExportError.notAnXlsx }
        self.parts = parts
    }

    private init(parts: [Part]) { self.parts = parts }

    public var partPaths: [String] { parts.map(\.path) }

    public func part(_ path: String) throws -> Data {
        guard let part = parts.first(where: { $0.path == path }) else { throw TemplateExportError.missingPart(path) }
        return part.data
    }

    public func partString(_ path: String) throws -> String {
        guard let text = String(data: try part(path), encoding: .utf8) else { throw TemplateExportError.unsupportedXML(path) }
        return text
    }

    /// Returns a copy with the given existing parts replaced; unknown paths are appended.
    public func replacing(_ replacements: [String: Data]) -> XlsxArchive {
        var result = parts.map { part in
            replacements[part.path].map { Part(path: part.path, data: $0, compressed: true) } ?? part
        }
        let known = Set(parts.map(\.path))
        for path in replacements.keys.sorted() where !known.contains(path) {
            result.append(Part(path: path, data: replacements[path]!, compressed: true))
        }
        return XlsxArchive(parts: result)
    }

    /// Serialises to zip bytes.
    public func data() throws -> Data {
        let archive: Archive
        do { archive = try Archive(data: Data(), accessMode: .create, pathEncoding: nil) } catch { throw TemplateExportError.notAnXlsx }
        for part in parts {
            let bytes = part.data
            try archive.addEntry(
                with: part.path, type: .file, uncompressedSize: Int64(bytes.count),
                compressionMethod: part.compressed ? .deflate : .none
            ) { position, size in
                bytes.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        guard let out = archive.data else { throw TemplateExportError.notAnXlsx }
        return out
    }

    private static func declaresWorkbook(_ contentTypes: Data) -> Bool {
        guard let text = String(data: contentTypes, encoding: .utf8) else { return false }
        return text.contains(workbookContentType)
    }
}
