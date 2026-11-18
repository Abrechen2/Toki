import Foundation

/// Encoding of cell text for `<t>` elements.
///
/// Layers: `encode` applies the OOXML `_xHHHH_` escaping and then XML-escapes the result.
/// When reading, XML entities are resolved by `XMLTagScanner.unescape` (or an XML parser),
/// and `decode` only reverses the `_xHHHH_` escaping.
enum SpreadsheetText {
    /// Excel's maximum number of characters (UTF-16 units) in a cell.
    static let maxLength = 32_767

    /// Truncates to `maxLength`, escapes control characters and literal `_xHHHH_`, then XML-escapes.
    static func encode(_ s: String) -> (xml: String, truncated: Bool) {
        let (text, truncated) = truncate(s)
        let scalars = Array(text.unicodeScalars)
        var out = ""
        out.reserveCapacity(scalars.count)
        for (i, scalar) in scalars.enumerated() {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "_" where isEscapeSequence(scalars, at: i): out += "_x005F_"
            case "\t", "\n": out.unicodeScalars.append(scalar)
            case _ where scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF:
                out += String(format: "_x%04X_", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return (out, truncated)
    }

    /// Reverses the `_xHHHH_` escaping of already XML-unescaped cell text.
    static func decode(_ xmlText: String) -> String {
        guard xmlText.contains("_x") else { return xmlText }
        let scalars = Array(xmlText.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            if isEscapeSequence(scalars, at: i),
               let value = UInt32(String(String.UnicodeScalarView(scalars[(i + 2)..<(i + 6)])), radix: 16),
               let decoded = Unicode.Scalar(value) {
                out.append(decoded)
                i += 7
            } else {
                out.append(scalars[i])
                i += 1
            }
        }
        return String(out)
    }

    private static func isEscapeSequence(_ s: [Unicode.Scalar], at i: Int) -> Bool {
        guard i + 6 < s.count, s[i] == "_", s[i + 1] == "x", s[i + 6] == "_" else { return false }
        return s[(i + 2)..<(i + 6)].allSatisfy { $0.properties.isASCIIHexDigit }
    }

    private static func truncate(_ s: String) -> (String, Bool) {
        guard s.utf16.count > maxLength else { return (s, false) }
        var units = 0
        var end = s.startIndex
        for index in s.indices {
            let width = s[index].utf16.count
            if units + width > maxLength { break }
            units += width
            end = s.index(after: index)
        }
        return (String(s[..<end]), true)
    }
}
