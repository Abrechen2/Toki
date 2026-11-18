import Foundation

/// A single worksheet cell address such as `C5` (1-based column and row).
public struct CellReference: Hashable, Codable, Sendable {
    public static let maxColumn = 16_384
    public static let maxRow = 1_048_576

    public let column: Int
    public let row: Int

    /// Parses an A1 reference (`"C5"`, `"AA10"`); throws `.invalidCellReference` otherwise.
    public init(_ a1: String) throws {
        let invalid = TemplateExportError.invalidCellReference(a1)
        let letters = a1.prefix { $0.isASCII && $0.isLetter }
        let digits = a1.dropFirst(letters.count)
        guard !letters.isEmpty, letters.count <= 3, !digits.isEmpty, digits.first != "0",
              digits.allSatisfy({ $0.isASCII && $0.isNumber }), digits.count <= 7,
              let row = Int(digits) else { throw invalid }
        let column = letters.uppercased().unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 }
        guard (1...Self.maxColumn).contains(column), (1...Self.maxRow).contains(row) else { throw invalid }
        self.column = column
        self.row = row
    }

    /// Creates a reference from 1-based indices; throws `.invalidCellReference` when out of bounds.
    public init(column: Int, row: Int) throws {
        guard (1...Self.maxColumn).contains(column), (1...Self.maxRow).contains(row) else {
            throw TemplateExportError.invalidCellReference("R\(row)C\(column)")
        }
        self.column = column
        self.row = row
    }

    /// The A1 notation, e.g. `"AB1"`.
    public var a1: String {
        var letters: [Character] = []
        var n = column
        while n > 0 {
            let rem = (n - 1) % 26
            letters.insert(Character(Unicode.Scalar(UInt8(65 + rem))), at: 0)
            n = (n - 1) / 26
        }
        return String(letters) + String(row)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(a1)
    }

    /// Row-major ordering (rows first, then columns).
    static func rowMajor(_ lhs: CellReference, _ rhs: CellReference) -> Bool {
        (lhs.row, lhs.column) < (rhs.row, rhs.column)
    }

    /// Parses `"H5:H35"` or a single `"H5"` into its (top-left, bottom-right) corners.
    static func range(_ text: String) throws -> (CellReference, CellReference) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 1 || parts.count == 2 else { throw TemplateExportError.invalidCellReference(text) }
        let a = try CellReference(parts[0])
        let b = try CellReference(parts.last!)
        return (try CellReference(column: min(a.column, b.column), row: min(a.row, b.row)),
                try CellReference(column: max(a.column, b.column), row: max(a.row, b.row)))
    }
}
