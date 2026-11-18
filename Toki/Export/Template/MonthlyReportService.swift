import Foundation
import TokiCore

/// Formats of the monthly report; the Shortcuts action offers the same three.
enum ReportFormat: String, CaseIterable, Codable, Sendable {
    case pdf, csv, template

    var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .csv: return "csv"
        case .template: return "xlsx"
        }
    }
}

struct MonthlyReport {
    var fileName: String
    var data: Data
    var warnings: [FillWarning] = []
    var mappingIssues: [MappingIssue] = []
}

enum MonthlyReportError: LocalizedError {
    case chooseTemplate
    case template(TemplateExportError)

    var errorDescription: String? {
        switch self {
        case .chooseTemplate: return String(localized: "Bitte eine Vorlage auswählen.")
        case .template(let error): return error.userText
        }
    }
}

/// Builds the report file of one month: the plain PDF or CSV, or the employer's template filled in.
@MainActor
enum MonthlyReportService {
    static func make(year: Int, month: Int, format: ReportFormat, template: ExportTemplate?, store: AppStore) throws -> MonthlyReport {
        let first = LocalDate(year, month, 1)
        switch format {
        case .pdf, .csv:
            let days = store.sortedDays.filter {
                $0.date >= first && $0.date <= first.lastOfMonth && (!$0.entries.isEmpty || $0.credit != nil)
            }
            let name = String(format: "Toki-%04d-%02d.%@", year, month, format.fileExtension)
            let data = format == .pdf
                ? PDFExporter.make(title: DateText.monthYear(first), days: days, store: store, periodEnd: first.lastOfMonth)
                : Data(CSVExport.make(days: days).utf8)
            return MonthlyReport(fileName: name, data: data)
        case .template:
            guard let template else { throw MonthlyReportError.chooseTemplate }
            let days = ReportDay.days(from: store.sortedDays.filter { $0.date.year == year })
            let employee = store.settings.compliance?.rules(forMonth: first)?.employeeName
            do {
                let result = try TemplateFiller.fill(
                    template: template.fileData, mapping: template.mapping, employeeName: employee?.isEmpty == false ? employee : nil,
                    year: year, throughMonth: month, days: days)
                let safe = template.name.replacingOccurrences(of: "/", with: "-")
                return MonthlyReport(fileName: String(format: "%@ %04d-%02d.xlsx", safe, year, month), data: result.data,
                                     warnings: result.warnings, mappingIssues: result.mappingIssues)
            } catch let error as TemplateExportError {
                throw MonthlyReportError.template(error)
            }
        }
    }

    /// "3 Tage mit zusammengefassten Pausen" and the like, one line per kind of warning.
    static func summary(_ warnings: [FillWarning]) -> [String] {
        let merged = warnings.filter { $0.kind == .breaksCollapsed }.count
        let shortened = warnings.filter { $0.kind == .textShortened }.count
        var lines: [String] = []
        if merged > 0 { lines.append(String(localized: "\(merged) Tage mit zusammengefassten Pausen")) }
        if shortened > 0 { lines.append(String(localized: "\(shortened) Texte gekürzt")) }
        return lines
    }
}

extension AbsenceKind {
    var localizedName: String {
        switch self {
        case .vacation: return EntryKind.vacation.localizedName
        case .sick: return EntryKind.sick.localizedName
        case .childSick: return EntryKind.childSick.localizedName
        case .publicHoliday: return EntryKind.publicHoliday.localizedName
        case .specialLeave: return EntryKind.specialLeave.localizedName
        case .overtimeReduction: return EntryKind.overtimeReduction.localizedName
        case .vacationCredit: return String(localized: "Urlaubstag-Gutschrift")
        }
    }
}

extension TemplateExportError {
    /// What the user sees; the cause stays in the case.
    var userText: String {
        switch self {
        case .notAnXlsx: return String(localized: "Die Datei ist keine Excel-Datei (.xlsx).")
        case .encrypted: return String(localized: "Die Datei ist passwortgeschützt. Bitte ohne Passwort speichern.")
        case .missingPart, .unsupportedXML: return String(localized: "Die Datei ist beschädigt oder wird nicht unterstützt.")
        case .missingSheet(let name): return String(localized: "Das Blatt „\(name)“ fehlt in der Vorlage.")
        case .cellHasFormula(let sheet, let cell):
            return String(localized: "Zelle \(cell) auf Blatt „\(sheet)“ enthält eine Formel. Bitte eine Eingabespalte wählen.")
        case .cellLocked(let sheet, let cell):
            return String(localized: "Zelle \(cell) auf Blatt „\(sheet)“ ist durch Blattschutz gesperrt.")
        case .invalidCellReference(let text): return String(localized: "Ungültige Zelle: \(text)")
        case .invalidMapping: return String(localized: "Die Zuordnung ist unvollständig oder widersprüchlich.")
        case .unmappedAbsence(let kind): return String(localized: "Für „\(kind.localizedName)“ ist in der Zuordnung kein Text hinterlegt.")
        case .crossesMidnight(let day, let month):
            return String(localized: "Am \(day).\(month). geht die Arbeitszeit über Mitternacht. Schalte in der Zuordnung „Vorlage rechnet über Mitternacht“ ein, wenn deine Vorlage das kann.")
        case .creditNotRepresentable(let day, let month):
            return String(localized: "Am \(day).\(month). lässt sich die Urlaubstag-Gutschrift nicht eintragen, weil die Vorlage keine Bemerkungsspalte hat.")
        case .tooLarge: return String(localized: "Die Datei ist zu groß.")
        }
    }
}

extension MappingIssue {
    var userText: String {
        switch kind {
        case .timeColumnNotTimeFormatted: return String(localized: "Blatt „\(sheet)“: Eine Zeitspalte ist in der Vorlage nicht als Uhrzeit formatiert.")
        case .absenceTextNotInList(let absence):
            return String(localized: "Blatt „\(sheet)“: „\(absence.localizedName)“ steht nicht in der Auswahlliste der Vorlage.")
        }
    }
}
