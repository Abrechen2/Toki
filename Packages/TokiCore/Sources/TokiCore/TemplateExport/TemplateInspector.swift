import Foundation

/// Proposes a `TemplateMapping` for an employer workbook from its header labels.
/// The result is only a suggestion; the user always confirms it.
public enum TemplateInspector {
    private static let headerRows = 1...20
    private static let headerColumns = 1...26

    private static let monthNames: [[String]] = [
        ["jan", "januar", "january"], ["feb", "februar", "february"], ["mrz", "mär", "märz", "mar", "march"],
        ["apr", "april"], ["mai", "may"], ["jun", "juni", "june"], ["jul", "juli", "july"],
        ["aug", "august"], ["sep", "sept", "september"], ["okt", "oct", "oktober", "october"],
        ["nov", "november"], ["dez", "dec", "dezember", "december"],
    ]

    /// Keyword phrases per field in matching order; the first field that matches a header cell wins.
    private static let fieldKeywords: [(field: ReportField, keywords: [[String]], excludesPause: Bool)] = [
        (.breakStart, [["pause", "von"], ["pause", "start"], ["pause", "beginn"], ["break", "start"]], false),
        (.breakEnd, [["pause", "bis"], ["pause", "ende"], ["break", "end"]], false),
        (.breakDuration, [["pause"], ["break"]], false),
        (.start, [["beginn"], ["start"], ["kommen"], ["arbeitsbeginn"]], true),
        (.end, [["ende"], ["end"], ["gehen"], ["arbeitsende"]], true),
        (.absence, [["abwesenheit"], ["absence"], ["fehlzeit"]], false),
        (.note, [["bemerkung"], ["bemerkungen"], ["notiz"], ["kommentar"], ["note"], ["notes"], ["comment"]], false),
    ]

    private static let absenceCandidates: [(kind: AbsenceKind, candidates: [String], fallback: String?)] = [
        (.vacation, ["urlaub", "vacation"], "Urlaub"),
        (.sick, ["krank", "sick"], "Krank"),
        (.specialLeave, ["sonderurlaub", "special leave"], "Sonderurlaub"),
        (.publicHoliday, ["feiertag", "holiday"], nil),
    ]

    /// Mapping guessed from the template, or nil when no header row with at least two known labels exists.
    public static func suggest(template: Data) throws -> TemplateMapping? {
        let workbook = try WorkbookIndex(archive: XlsxArchive(data: template))
        guard let first = workbook.sheetNames.first else { return nil }
        let monthSheets = Self.monthSheets(in: workbook.sheetNames)
        let layout: SheetLayout = monthSheets.map { .perMonth($0) } ?? .single(first)
        let headerSheet = monthSheets?.first ?? first

        let headerTexts = try workbook.cellTexts(sheet: headerSheet, rows: headerRows, columns: headerColumns)
        guard let (headerRow, columns) = findHeader(in: headerTexts) else { return nil }

        let labelSheets = monthSheets ?? [first]
        let (name, year) = try findNameAndYear(in: workbook, headerSheet: headerSheet, headerTexts: headerTexts,
                                               labelSheets: labelSheets, headerRow: headerRow)
        let absenceItems: [String]? = try columns[.absence].flatMap {
            try workbook.listValidation(sheet: headerSheet, at: CellReference(column: $0, row: headerRow + 1))
        }
        return TemplateMapping(
            layout: layout, firstDataRow: headerRow + 1, columns: columns,
            employeeName: name, year: year, absenceTexts: absenceTexts(from: absenceItems))
    }

    // MARK: - Month sheets

    private static func monthSheets(in names: [String]) -> [String]? {
        var result: [String] = []
        for (index, aliases) in monthNames.enumerated() {
            let accepted = Set(aliases + [String(format: "%02d", index + 1)])
            guard let match = names.first(where: { accepted.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) })
            else { return nil }
            result.append(match)
        }
        return Set(result).count == 12 ? result : nil
    }

    // MARK: - Header row

    private static func findHeader(in texts: [CellReference: String]) -> (row: Int, columns: [ReportField: Int])? {
        for row in headerRows {
            var columns: [ReportField: Int] = [:]
            for column in headerColumns {
                guard let text = texts[try! CellReference(column: column, row: row)],
                      let field = field(for: text), columns[field] == nil else { continue }
                columns[field] = column
            }
            if columns.count >= 2 { return (row, columns) }
        }
        return nil
    }

    private static func field(for header: String) -> ReportField? {
        let words = Self.words(header)
        let hasPause = words.contains { $0.hasPrefix("pause") || $0 == "break" }
        for entry in fieldKeywords where !(entry.excludesPause && hasPause) {
            if entry.keywords.contains(where: { matches($0, in: words) }) { return entry.field }
        }
        return nil
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// Consecutive words must equal the keyword words; the last one may also merely end with its keyword (compounds).
    private static func matches(_ keyword: [String], in words: [String]) -> Bool {
        guard words.count >= keyword.count else { return false }
        for start in 0...(words.count - keyword.count) {
            let slice = words[start..<(start + keyword.count)]
            let leading = zip(slice.dropLast(), keyword.dropLast()).allSatisfy { $0 == $1 }
            if leading, let last = slice.last, let key = keyword.last, last.hasSuffix(key) { return true }
        }
        return false
    }

    // MARK: - Name and year

    private static func findNameAndYear(
        in workbook: WorkbookIndex, headerSheet: String, headerTexts: [CellReference: String],
        labelSheets: [String], headerRow: Int
    ) throws -> (name: CellAddress?, year: CellAddress?) {
        var name: CellAddress?
        var year: CellAddress?
        for sheet in workbook.sheetNames where name == nil || year == nil {
            let texts = sheet == headerSheet
                ? headerTexts : try workbook.cellTexts(sheet: sheet, rows: headerRows, columns: headerColumns)
            let isMonthSheet = labelSheets.contains(sheet)
            let ordered = texts.sorted { CellReference.rowMajor($0.key, $1.key) }
            for (ref, text) in ordered where !(isMonthSheet && ref.row == headerRow) {
                guard let word = words(text).first,
                      let right = try? CellReference(column: ref.column + 1, row: ref.row) else { continue }
                if name == nil, word == "name" { name = CellAddress(sheet: sheet, cell: right) }
                if year == nil, word == "jahr" || word == "year" { year = CellAddress(sheet: sheet, cell: right) }
            }
        }
        return (name, year)
    }

    // MARK: - Absence texts

    private static func absenceTexts(from items: [String]?) -> [AbsenceKind: String] {
        var result: [AbsenceKind: String] = [:]
        for entry in absenceCandidates {
            let listed = items?.first { item in
                entry.candidates.contains(item.trimmingCharacters(in: .whitespaces).lowercased())
            }
            if let text = listed ?? entry.fallback { result[entry.kind] = text }
        }
        return result
    }
}
