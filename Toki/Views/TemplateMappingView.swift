import SwiftUI
import TokiCore

/// Where the input cells of an employer template are. Saving checks the mapping against the file.
struct TemplateMappingView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var template: ExportTemplate
    var hint: String?
    @State private var sheets: [String] = []
    @State private var nameCell = ""
    @State private var yearCell = ""
    @State private var problem: String?
    @State private var issues: [String] = []

    private static let absences: [AbsenceKind] = [.vacation, .sick, .childSick, .publicHoliday, .specialLeave, .overtimeReduction]
    private static let fields: [(ReportField, String)] = [
        (.start, String(localized: "Beginn")), (.breakStart, String(localized: "Pause von")),
        (.breakEnd, String(localized: "Pause bis")), (.breakDuration, String(localized: "Pausendauer")),
        (.end, String(localized: "Ende")), (.absence, String(localized: "Abwesenheit")), (.note, String(localized: "Bemerkung")),
    ]

    var body: some View {
        Form {
            Section("Name") { TextField("Name der Vorlage", text: $template.name) }
            if let hint { Section { Text(hint).font(.footnote).foregroundStyle(Theme.warningText) } }
            layoutSection
            Section {
                Stepper("Erste Datenzeile: \(template.mapping.firstDataRow)", value: $template.mapping.firstDataRow, in: 1...200)
            } footer: { Text("Zeile des 1. Tags. Jeder weitere Tag steht darunter.") }
            Section("Spalten") {
                ForEach(Self.fields, id: \.0) { field, title in
                    Picker(title, selection: column(field)) {
                        Text("—").tag(0)
                        ForEach(1...26, id: \.self) { Text(letter($0)).tag($0) }
                    }
                }
            }
            Section {
                TextField("Blatt!Zelle, z. B. Einstellungen!B3", text: $nameCell).autocorrectionDisabled().textInputAutocapitalization(.never)
                TextField("Jahr: Blatt!Zelle", text: $yearCell).autocorrectionDisabled().textInputAutocapitalization(.never)
            } header: { Text("Einzelne Zellen (optional)") } footer: { Text("Name des Mitarbeiters und Jahr, falls die Vorlage sie oben erwartet.") }
            Section {
                ForEach(Self.absences, id: \.self) { kind in
                    LabeledContent(kind.localizedName) {
                        TextField("Text in der Vorlage", text: absenceText(kind)).multilineTextAlignment(.trailing)
                    }
                }
            } header: { Text("Abwesenheiten") } footer: { Text("Der Text, den die Vorlage für diese Tagesart erwartet, z. B. aus ihrer Auswahlliste.") }
            Section {
                TextField("Gutschrift-Text", text: Binding(
                    get: { template.mapping.creditNotePrefix ?? "" },
                    set: { template.mapping.creditNotePrefix = $0.isEmpty ? nil : $0 }))
                Toggle("Vorlage rechnet über Mitternacht", isOn: $template.mapping.wrapsMidnight)
            } footer: { Text("Die Urlaubstag-Gutschrift steht in der Bemerkung. Schalte Mitternacht ein, wenn die Formeln der Vorlage Nachtschichten korrekt rechnen.") }
            if !issues.isEmpty {
                Section { ForEach(issues, id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.warningText) } }
            }
            if let problem {
                Section { Text(problem).font(.footnote).foregroundStyle(Theme.negativeText) }
            }
        }
        .navigationTitle("Zuordnung")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save).accessibilityIdentifier("saveMapping") }
        }
        .onAppear(perform: load)
    }

    private var layoutSection: some View {
        Section {
            Picker("Aufbau", selection: Binding(get: { isPerMonth }, set: setLayout)) {
                Text("Ein Blatt pro Monat").tag(true)
                Text("Ein Blatt für den Monat").tag(false)
            }
            if case .single(let name) = template.mapping.layout {
                sheetPicker("Blatt", selection: name) { template.mapping.layout = .single($0) }
            } else if case .perMonth(let names) = template.mapping.layout {
                DisclosureGroup("Blätter der 12 Monate") {
                    ForEach(0..<12, id: \.self) { index in
                        sheetPicker(Calendar.current.monthSymbols[index], selection: names[index]) {
                            var copy = names
                            copy[index] = $0
                            template.mapping.layout = .perMonth(copy)
                        }
                    }
                }
            }
        }
    }

    private func sheetPicker(_ title: String, selection: String, set: @escaping (String) -> Void) -> some View {
        Picker(title, selection: Binding(get: { selection }, set: set)) {
            ForEach(sheets + (sheets.contains(selection) ? [] : [selection]), id: \.self) { Text($0).tag($0) }
        }
    }

    private var isPerMonth: Bool {
        if case .perMonth = template.mapping.layout { return true }
        return false
    }

    private func setLayout(_ perMonth: Bool) {
        let first = sheets.first ?? ""
        if perMonth {
            template.mapping.layout = .perMonth((0..<12).map { sheets.indices.contains($0 + 1) ? sheets[$0 + 1] : first })
        } else {
            template.mapping.layout = .single(first)
        }
    }

    private func letter(_ column: Int) -> String {
        (try? CellReference(column: column, row: 1).a1).map { String($0.dropLast()) } ?? "?"
    }

    private func column(_ field: ReportField) -> Binding<Int> {
        Binding(get: { template.mapping.columns[field] ?? 0 },
                set: { template.mapping.columns[field] = $0 == 0 ? nil : $0 })
    }

    private func absenceText(_ kind: AbsenceKind) -> Binding<String> {
        Binding(get: { template.mapping.absenceTexts[kind] ?? "" },
                set: { template.mapping.absenceTexts[kind] = $0.isEmpty ? nil : $0 })
    }

    private func load() {
        sheets = (try? WorkbookIndex(archive: XlsxArchive(data: template.fileData)).sheetNames) ?? []
        nameCell = text(of: template.mapping.employeeName)
        yearCell = text(of: template.mapping.year)
    }

    private func text(of address: CellAddress?) -> String { address.map { "\($0.sheet)!\($0.cell.a1)" } ?? "" }

    private func address(_ text: String) throws -> CellAddress? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        guard let bang = trimmed.lastIndex(of: "!") else { throw TemplateExportError.invalidCellReference(trimmed) }
        return CellAddress(sheet: String(trimmed[..<bang]), cell: try CellReference(String(trimmed[trimmed.index(after: bang)...])))
    }

    private func save() {
        problem = nil
        do {
            template.mapping.employeeName = try address(nameCell)
            template.mapping.year = try address(yearCell)
            let index = try WorkbookIndex(archive: XlsxArchive(data: template.fileData))
            issues = try template.mapping.validate(against: index).map(\.userText)
            store.saveTemplate(template)
            if issues.isEmpty { dismiss() }
        } catch let failure as TemplateExportError {
            problem = failure.userText
        } catch {
            problem = error.localizedDescription
        }
    }
}
