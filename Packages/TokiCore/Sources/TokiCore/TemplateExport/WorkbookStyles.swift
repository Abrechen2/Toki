import Foundation

/// Cell formats from `xl/styles.xml`: number format ids/codes and protection flags per `cellXfs` entry.
struct WorkbookStyles: Sendable {
    private struct Format: Sendable { let numFmtId: Int; let locked: Bool }

    private let formats: [Format]
    private let customCodes: [Int: String]

    /// Without a styles part every style index resolves to General and locked.
    static let empty = WorkbookStyles(formats: [], customCodes: [:])

    private init(formats: [Format], customCodes: [Int: String]) {
        self.formats = formats
        self.customCodes = customCodes
    }

    init(xml: String) throws {
        let tree = try XMLElementTree(xml)
        var codes: [Int: String] = [:]
        for container in tree.children(of: tree.root, named: "numFmts") {
            for fmt in tree.children(of: container, named: "numFmt") {
                let a = tree[fmt].tag.attributes
                if let id = a["numFmtId"].flatMap({ Int($0) }), let code = a["formatCode"] { codes[id] = code }
            }
        }
        var formats: [Format] = []
        for container in tree.children(of: tree.root, named: "cellXfs") {
            for xf in tree.children(of: container, named: "xf") {
                let id = tree[xf].tag.attributes["numFmtId"].flatMap { Int($0) } ?? 0
                let locked = tree.children(of: xf, named: "protection").first
                    .map { !["0", "false"].contains(tree[$0].tag.attributes["locked"]) } ?? true
                formats.append(Format(numFmtId: id, locked: locked))
            }
        }
        self.init(formats: formats, customCodes: codes)
    }

    func isLocked(style: Int) -> Bool { format(style)?.locked ?? true }

    func isTime(style: Int) -> Bool {
        guard let id = format(style)?.numFmtId else { return false }
        if (18...22).contains(id) || (45...47).contains(id) { return true }
        return customCodes[id].map(Self.isTimeCode) ?? false
    }

    private func format(_ style: Int) -> Format? { formats.indices.contains(style) ? formats[style] : nil }

    /// True if the code shows hours and minutes; quoted text, escaped characters and
    /// bracket sections other than `[h]`/`[m]`/`[s]` (colours, locale, conditions) are ignored.
    static func isTimeCode(_ code: String) -> Bool {
        var visible = ""
        var chars = code.makeIterator()
        while let c = chars.next() {
            switch c {
            case "\"":
                while let q = chars.next(), q != "\"" {}
            case "\\", "_", "*":
                _ = chars.next()
            case "[":
                var section = ""
                while let q = chars.next(), q != "]" { section.append(q) }
                if ["h", "hh", "m", "mm", "s", "ss"].contains(section.lowercased()) { visible += section.lowercased() }
            default:
                visible.append(Character(c.lowercased()))
            }
        }
        return visible.contains("h") && visible.contains("m")
    }
}
