import AppIntents
import SwiftData
import TokiCore
import UniformTypeIdentifiers

extension ReportFormat: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Format" }
    static var caseDisplayRepresentations: [ReportFormat: DisplayRepresentation] {
        [.pdf: "PDF", .csv: "CSV", .template: "Excel-Vorlage"]
    }

    var contentType: UTType {
        switch self {
        case .pdf: return .pdf
        case .csv: return .commaSeparatedText
        case .template: return UTType(importedAs: "org.openxmlformats.spreadsheetml.sheet")
        }
    }
}

struct ExportTemplateEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Vorlage" }
    static var defaultQuery = ExportTemplateQuery()

    var id: UUID
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ExportTemplateQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ExportTemplateEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ExportTemplateEntity] {
        let store = AppStore(context: try AppPersistence.shared.get().mainContext, onboardingAllowed: false)
        return store.exportTemplates().map { ExportTemplateEntity(id: $0.id, name: $0.name) }
    }
}

/// Shortcuts action: makes last month's (or a chosen month's) report as a file for the next step of the shortcut.
struct CreateMonthlyReportIntent: AppIntent {
    static var title: LocalizedStringResource { "Monatsnachweis erstellen" }
    static var description = IntentDescription("Erstellt den Nachweis eines Monats als PDF, CSV oder in der Excel-Vorlage deines Arbeitgebers.")
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Monat", description: "Ein beliebiger Tag des Monats. Ohne Angabe: der Vormonat.")
    var month: Date?

    @Parameter(title: "Format", default: .pdf)
    var format: ReportFormat

    @Parameter(title: "Vorlage")
    var template: ExportTemplateEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Monatsnachweis \(\.$month) als \(\.$format) mit \(\.$template)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        let store = AppStore(context: try AppPersistence.shared.get().mainContext, onboardingAllowed: false)
        let target = ReportMonth.resolve(date: month, now: Date(), calendar: Calendar.current)
        let templates = store.exportTemplates()
        let chosen = format == .template
            ? (template.flatMap { id in templates.first { $0.id == id.id } } ?? (templates.count == 1 ? templates.first : nil))
            : nil
        let report = try MonthlyReportService.make(year: target.year, month: target.month, format: format,
                                                   template: chosen, store: store)
        let title = DateText.monthYear(LocalDate(target.year, target.month, 1))
        let warnings = MonthlyReportService.summary(report.warnings) + report.mappingIssues.map(\.userText)
        let dialog = ([String(localized: "Monatsnachweis \(title) erstellt.")] + warnings).joined(separator: " ")
        let file = IntentFile(data: report.data, filename: report.fileName, type: format.contentType)
        return .result(value: file, dialog: IntentDialog(stringLiteral: dialog))
    }
}

struct TokiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CreateMonthlyReportIntent(),
                    phrases: ["Monatsnachweis mit \(.applicationName) erstellen", "Create monthly report with \(.applicationName)"],
                    shortTitle: "Monatsnachweis", systemImageName: "doc.text")
    }
}
