import SwiftUI
import TokiCore
import UniformTypeIdentifiers

/// Export → Firmenvorlagen: import an employer's Excel timesheet and map its input cells once.
struct TemplateListView: View {
    @Environment(AppStore.self) private var store
    @State private var templates: [ExportTemplate] = []
    @State private var importing = false
    @State private var editing: ExportTemplate?
    @State private var hint: String?
    @State private var error: String?

    private static let xlsx = UTType(importedAs: "org.openxmlformats.spreadsheetml.sheet")

    var body: some View {
        List {
            Section {
                ForEach(templates) { template in
                    Button { editing = template } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.name).foregroundStyle(Color.primary)
                            Text(layoutText(template.mapping)).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .accessibilityIdentifier("template-\(template.name)")
                }
                .onDelete { offsets in
                    offsets.map { templates[$0].id }.forEach(store.deleteTemplate)
                    reload()
                }
                Button { importing = true } label: { Label("Vorlage importieren", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("importTemplate")
            } footer: {
                Text("Importiere die Excel-Vorlage (.xlsx), die dein Arbeitgeber ausgibt, und ordne einmal zu, wo Beginn, Pause, Ende, Abwesenheit und Bemerkung stehen. Toki füllt nur diese Zellen. Formeln und Formate bleiben unverändert.")
            }
            if let hint {
                Section { Text(hint).font(.footnote).foregroundStyle(Theme.warningText) }
            }
        }
        .navigationTitle("Firmenvorlagen")
        .onAppear(perform: reload)
        .fileImporter(isPresented: $importing, allowedContentTypes: [Self.xlsx, UTType(filenameExtension: "xlsx")].compactMap { $0 }) { result in
            importFile(result)
        }
        .sheet(item: $editing, onDismiss: reload) { template in
            NavigationStack { TemplateMappingView(template: template, hint: hint) }
        }
        .alert("Import fehlgeschlagen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func reload() { templates = store.exportTemplates() }

    private func layoutText(_ mapping: TemplateMapping) -> String {
        switch mapping.layout {
        case .perMonth: return String(localized: "Ein Blatt pro Monat")
        case .single: return String(localized: "Ein Blatt für den Monat")
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let failure):
            error = failure.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let suggestion = try TemplateInspector.suggest(template: data)
                let sheets = try WorkbookIndex(archive: XlsxArchive(data: data)).sheetNames
                let fallback = TemplateMapping(layout: .single(sheets.first ?? ""), firstDataRow: 2, columns: [:])
                hint = suggestion == nil ? String(localized: "Keine Kopfzeile erkannt – bitte Spalten selbst zuordnen.") : nil
                editing = ExportTemplate(id: UUID(), name: url.deletingPathExtension().lastPathComponent, fileData: data,
                                         mapping: suggestion ?? fallback, createdAt: Date())
            } catch let failure as TemplateExportError {
                error = failure.userText
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
