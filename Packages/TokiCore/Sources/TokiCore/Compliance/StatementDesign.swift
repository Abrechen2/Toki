import Foundation

/// How the employer-facing statement PDF looks. None of it changes the numbers, so it is applied when
/// a PDF is drawn, not frozen with the statement.
public struct StatementDesign: Hashable, Codable, Sendable {
    public enum CheckColumn: String, Codable, CaseIterable, Sendable {
        /// Only when a day has something to report: a violation, a note or an open obligation.
        case automatic
        case always
        case never
    }

    public var checkColumn: CheckColumn = .automatic
    /// Wordmark at the top left of every page; empty = none.
    public var brandName = ""
    /// Accent colour of the wordmark, the rule and the table header as `RRGGBB`; nil = black.
    public var accentHex: String?
    /// One line at the bottom of every page, e.g. the company address; empty = none.
    public var footerLine = ""

    public init() {}

    /// Red, green and blue of `RRGGBB` (a leading `#` is allowed); nil for anything else.
    public static func rgb(fromHex hex: String) -> [UInt8]? {
        let text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return [UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }
}

extension MonthStatement {
    /// True when some row has a check text beyond "ok" (also "ok (…)" notes count as ok) and "–", or is
    /// styled as a violation.
    public var needsCheckColumn: Bool {
        rows.contains { row in
            row.style == .violation || !(row.check == "–" || row.check.isEmpty || row.check.hasPrefix("ok"))
        }
    }
}
