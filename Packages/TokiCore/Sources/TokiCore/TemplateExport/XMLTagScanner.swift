import Foundation

/// One start, end or empty-element tag with its exact position in the source string.
struct XMLTag {
    enum Kind { case open, close, selfClosing }
    let kind: Kind
    let prefix: String?
    let localName: String
    /// Entity-decoded values keyed by qualified name (`r`, `xml:space`).
    let attributes: [String: String]
    let range: Range<String.Index>
    /// Source range of each attribute including its leading whitespace, keyed by qualified name.
    let attributeRanges: [String: Range<String.Index>]
}

/// Minimal tokenizer that lists tags with byte-exact ranges, so callers can splice the source.
///
/// Skips comments, CDATA sections, processing instructions, `<!DOCTYPE>` and character data.
struct XMLTagScanner {
    private let xml: String
    private var bytes: String.UTF8View { xml.utf8 }

    init(_ xml: String) { self.xml = xml }

    func tags(in range: Range<String.Index>? = nil) throws -> [XMLTag] {
        var i = range?.lowerBound ?? bytes.startIndex
        let end = range?.upperBound ?? bytes.endIndex
        var result: [XMLTag] = []
        while let lt = find("<", from: i, to: end) {
            if matches("<!--", at: lt, end) {
                i = try skip(past: "-->", from: lt, to: end)
            } else if matches("<![CDATA[", at: lt, end) {
                i = try skip(past: "]]>", from: lt, to: end)
            } else if matches("<?", at: lt, end) {
                i = try skip(past: "?>", from: lt, to: end)
            } else if matches("<!", at: lt, end) {
                i = try skip(past: ">", from: lt, to: end)
                if find("[", from: lt, to: i) != nil { throw unsupported("DOCTYPE with internal subset") }
            } else {
                let tag = try parseTag(at: lt, end: end)
                result.append(tag)
                i = tag.range.upperBound
            }
        }
        return result
    }

    /// Resolves the five predefined entities and numeric character references.
    static func unescape(_ text: Substring) throws -> String {
        guard text.contains("&") else { return String(text) }
        var out = ""
        var rest = text
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            guard let semi = rest[amp...].firstIndex(of: ";") else { throw unsupported("unterminated entity") }
            let name = rest[rest.index(after: amp)..<semi]
            switch name {
            case "lt": out += "<"
            case "gt": out += ">"
            case "amp": out += "&"
            case "quot": out += "\""
            case "apos": out += "'"
            default:
                let hex = name.hasPrefix("#x") || name.hasPrefix("#X")
                let digits = name.dropFirst(hex ? 2 : 1)
                guard name.hasPrefix("#"), let value = UInt32(digits, radix: hex ? 16 : 10),
                      let scalar = Unicode.Scalar(value) else { throw unsupported("unknown entity &\(name);") }
                out.unicodeScalars.append(scalar)
            }
            rest = rest[rest.index(after: semi)...]
        }
        return out + rest
    }

    private static func unsupported(_ reason: String) -> TemplateExportError { .unsupportedXML(reason) }
    private func unsupported(_ reason: String) -> TemplateExportError { .unsupportedXML(reason) }

    private func parseTag(at lt: String.Index, end: String.Index) throws -> XMLTag {
        var i = bytes.index(after: lt)
        let isClose = i < end && bytes[i] == UInt8(ascii: "/")
        if isClose { i = bytes.index(after: i) }
        let nameStart = i
        while i < end, !isSpace(bytes[i]), bytes[i] != UInt8(ascii: ">"), bytes[i] != UInt8(ascii: "/") {
            i = bytes.index(after: i)
        }
        guard nameStart < i else { throw unsupported("empty tag name") }
        let name = String(xml[nameStart..<i])
        var attributes: [String: String] = [:]
        var ranges: [String: Range<String.Index>] = [:]
        var kind: XMLTag.Kind = isClose ? .close : .open
        while true {
            let attrStart = i
            i = skipSpace(from: i, to: end)
            guard i < end else { throw unsupported("unterminated tag <\(name)") }
            if bytes[i] == UInt8(ascii: ">") { break }
            if bytes[i] == UInt8(ascii: "/"), !isClose {
                i = bytes.index(after: i)
                guard i < end, bytes[i] == UInt8(ascii: ">") else { throw unsupported("bad empty tag <\(name)") }
                kind = .selfClosing
                break
            }
            guard !isClose else { throw unsupported("attributes in end tag </\(name)") }
            let (attrName, value, after) = try parseAttribute(from: i, end: end, tag: name)
            attributes[attrName] = value
            ranges[attrName] = attrStart..<after
            i = after
        }
        let colon = name.firstIndex(of: ":")
        return XMLTag(kind: kind,
                      prefix: colon.map { String(name[..<$0]) },
                      localName: colon.map { String(name[name.index(after: $0)...]) } ?? name,
                      attributes: attributes,
                      range: lt..<bytes.index(after: i),
                      attributeRanges: ranges)
    }

    private func parseAttribute(from start: String.Index, end: String.Index, tag: String) throws
        -> (String, String, String.Index) {
        var i = start
        while i < end, !isSpace(bytes[i]), bytes[i] != UInt8(ascii: "=") { i = bytes.index(after: i) }
        let name = String(xml[start..<i])
        i = skipSpace(from: i, to: end)
        guard i < end, bytes[i] == UInt8(ascii: "=") else { throw unsupported("attribute without value in <\(tag)") }
        i = skipSpace(from: bytes.index(after: i), to: end)
        guard i < end, bytes[i] == UInt8(ascii: "\"") || bytes[i] == UInt8(ascii: "'") else {
            throw unsupported("unquoted attribute in <\(tag)")
        }
        let quote = bytes[i]
        let valueStart = bytes.index(after: i)
        var j = valueStart
        while j < end, bytes[j] != quote {
            guard bytes[j] != UInt8(ascii: "<") else { throw unsupported("'<' in attribute of <\(tag)") }
            j = bytes.index(after: j)
        }
        guard j < end else { throw unsupported("unterminated attribute in <\(tag)") }
        return (name, try Self.unescape(xml[valueStart..<j]), bytes.index(after: j))
    }

    private func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D }

    private func skipSpace(from start: String.Index, to end: String.Index) -> String.Index {
        var i = start
        while i < end, isSpace(bytes[i]) { i = bytes.index(after: i) }
        return i
    }

    private func matches(_ pattern: String, at start: String.Index, _ end: String.Index) -> Bool {
        var i = start
        for b in pattern.utf8 {
            guard i < end, bytes[i] == b else { return false }
            i = bytes.index(after: i)
        }
        return true
    }

    private func find(_ pattern: String, from start: String.Index, to end: String.Index) -> String.Index? {
        let first = pattern.utf8.first!
        var i = start
        while i < end {
            if bytes[i] == first, matches(pattern, at: i, end) { return i }
            i = bytes.index(after: i)
        }
        return nil
    }

    private func skip(past pattern: String, from start: String.Index, to end: String.Index) throws -> String.Index {
        guard let hit = find(pattern, from: bytes.index(after: start), to: end) else {
            throw unsupported("unterminated \(pattern) construct")
        }
        return bytes.index(hit, offsetBy: pattern.utf8.count)
    }
}

/// Element nesting built from `XMLTagScanner` output (character data is not represented).
struct XMLElementTree {
    struct Element {
        let tag: XMLTag
        var closeTag: XMLTag?
        var children: [Int] = []
        /// From `<` of the start tag to `>` of the end tag (or the empty-element tag).
        var full: Range<String.Index> { tag.range.lowerBound..<(closeTag?.range.upperBound ?? tag.range.upperBound) }
        /// Content between start and end tag; nil for empty-element tags.
        var inner: Range<String.Index>? { closeTag.map { tag.range.upperBound..<$0.range.lowerBound } }
        var localName: String { tag.localName }
    }

    private(set) var elements: [Element] = []
    let root: Int

    init(_ xml: String) throws {
        var stack: [Int] = []
        var roots: [Int] = []
        for tag in try XMLTagScanner(xml).tags(in: nil) {
            switch tag.kind {
            case .open, .selfClosing:
                elements.append(Element(tag: tag))
                let index = elements.count - 1
                if let parent = stack.last { elements[parent].children.append(index) } else { roots.append(index) }
                if tag.kind == .open { stack.append(index) }
            case .close:
                guard let open = stack.popLast(), elements[open].tag.localName == tag.localName,
                      elements[open].tag.prefix == tag.prefix else {
                    throw TemplateExportError.unsupportedXML("mismatched end tag </\(tag.localName)>")
                }
                elements[open].closeTag = tag
            }
        }
        guard stack.isEmpty else { throw TemplateExportError.unsupportedXML("unclosed element") }
        guard roots.count == 1 else { throw TemplateExportError.unsupportedXML("expected one root element") }
        root = roots[0]
    }

    subscript(index: Int) -> Element { elements[index] }

    func children(of index: Int, named name: String) -> [Int] {
        elements[index].children.filter { elements[$0].localName == name }
    }
}
