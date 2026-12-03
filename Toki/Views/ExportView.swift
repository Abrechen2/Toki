import QuickLook
import SwiftUI
import TokiCore

struct ExportView: View {
    enum Period: Hashable { case month, year, custom }

    @Environment(AppStore.self) private var store
    @State private var period: Period = .month
    @State private var month = LocalDate.today().firstOfMonth
    @State private var customStart = LocalDate.today().firstOfMonth
    @State private var customEnd = LocalDate.today()
    /// nil = all entries; otherwise only this category.
    @State private var categoryID: UUID?
    @State private var file: URL?
    /// The file in Quick Look: a PDF or a filled template opens at once, so it can be checked before it is sent.
    @State private var previewURL: URL?
    @State private var error: String?
    @State private var templates: [ExportTemplate] = []
    /// Check column of this month PDF; nil = as set in Mehr → PDF-Design.
    @State private var checkChoice: StatementDesign.CheckColumn?
    @State private var notes: [String] = []

    private var range: (start: LocalDate, end: LocalDate) {
        switch period {
        case .month: return (month.firstOfMonth, month.lastOfMonth)
        case .year: return (LocalDate(month.year, 1, 1), LocalDate(month.year, 12, 31))
        case .custom: return (min(customStart, customEnd), max(customStart, customEnd))
        }
    }

    private var title: String {
        switch period {
        case .month: return DateText.monthYear(month)
        case .year: return String(month.year)
        case .custom: return "\(range.start.display) – \(range.end.display)"
        }
    }

    private var days: [DayRecord] {
        store.sortedDays.filter { $0.date >= range.start && $0.date <= range.end && (!$0.entries.isEmpty || $0.credit != nil) }
    }

    private var report: CategoryReport? {
        categoryID.map { CategoryReport(days: store.sortedDays, categoryID: $0, from: range.start, to: range.end) }
    }

    var body: some View {
        NavigationStack {
            Form {
                MonthCloseList()
                if !store.settings.categories.isEmpty {
                    Section {
                        Picker("Inhalt", selection: $categoryID) {
                            Text("Alle Einträge").tag(UUID?.none)
                            ForEach(store.settings.categories) { category in
                                Text(category.isJob ? String(localized: "Job: \(category.name)") : category.name)
                                    .tag(UUID?.some(category.id))
                            }
                        }
                        .accessibilityIdentifier("exportCategory")
                    } footer: {
                        if categoryID != nil {
                            Text("Nur die Einträge dieser Kategorie mit Datum, Zeit, Pause, Stunden, Notiz und Summe.")
                        }
                    }
                }
                Section("Zeitraum") {
                    Picker("Zeitraum", selection: $period) {
                        Text("Monat").tag(Period.month)
                        Text("Jahr").tag(Period.year)
                        Text("Von–bis").tag(Period.custom)
                    }
                    .pickerStyle(.segmented)
                    if period == .custom {
                        DatePicker("Von", selection: LocalDate.binding($customStart), displayedComponents: .date)
                        DatePicker("Bis", selection: LocalDate.binding($customEnd), displayedComponents: .date)
                    } else {
                        HStack {
                            Button { month = month.addingMonths(period == .month ? -1 : -12) } label: { Image(systemName: "chevron.left") }
                            Spacer()
                            Text(title).monospacedDigit()
                            Spacer()
                            Button { month = month.addingMonths(period == .month ? 1 : 12) } label: { Image(systemName: "chevron.right") }
                        }
                        .buttonStyle(.borderless)
                    }
                    if let report {
                        LabeledContent("Einträge", value: "\(report.rows.count)")
                        LabeledContent("Summe", value: HoursFormat.plain(report.totalSeconds))
                            .accessibilityIdentifier("exportCategoryTotal")
                    } else {
                        LabeledContent("Tage mit Einträgen", value: "\(days.count)")
                    }
                }
                if !templates.isEmpty { templateSection }
                Section {
                    if period == .month && report == nil { CheckColumnPicker(choice: $checkChoice) }
                    Button { export(pdf: true) } label: { Label("PDF ansehen", systemImage: "doc.richtext") }
                        .accessibilityIdentifier("exportPDF")
                    Button { export(pdf: false) } label: { Label("CSV ansehen", systemImage: "tablecells") }
                    if let file {
                        Button { previewURL = file } label: { Label("\(file.lastPathComponent) ansehen", systemImage: "eye") }
                            .accessibilityIdentifier("previewExport")
                        ShareLink(item: file) { Label("\(file.lastPathComponent) teilen", systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("shareExport")
                    }
                } footer: {
                    Text("CSV mit Semikolon und deutschem Dezimalkomma.")
                }
            }
            .navigationTitle("Export")
            .onAppear { templates = store.exportTemplates() }
            .quickLookPreview($previewURL)
            .onChange(of: period) { file = nil }
            .onChange(of: month) { file = nil }
            .onChange(of: categoryID) { file = nil }
            .onChange(of: checkChoice) { file = nil }
            .onChange(of: customStart) { file = nil }
            .onChange(of: customEnd) { file = nil }
            .alert("Export fehlgeschlagen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    private var templateSection: some View {
        Section {
            ForEach(templates) { template in
                Button { exportTemplate(template) } label: {
                    Label("\(template.name) ausfüllen", systemImage: "tablecells.badge.ellipsis")
                }
                .accessibilityIdentifier("fill-\(template.name)")
            }
            ForEach(notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.warningText) }
        } header: {
            Text("Firmenvorlagen")
        } footer: {
            if !templates.isEmpty {
                Text("Summen in der Vorlage berechnet Excel nach den Formeln deines Arbeitgebers. Gilt für den gewählten Monat.")
            }
        }
    }

    private func exportTemplate(_ template: ExportTemplate) {
        notes = []
        do {
            let report = try MonthlyReportService.make(year: month.year, month: month.month, format: .template,
                                                       template: template, store: store)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(report.fileName)
            try report.data.write(to: url, options: .atomic)
            file = url
            previewURL = url
            notes = MonthlyReportService.summary(report.warnings) + report.mappingIssues.map(\.userText)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var fileName: String {
        let prefix = store.category(categoryID).map { "Toki-\($0.name.replacingOccurrences(of: "/", with: "-"))" } ?? "Toki"
        switch period {
        case .month: return String(format: "%@-%04d-%02d", prefix, month.year, month.month)
        case .year: return "\(prefix)-\(month.year)"
        case .custom: return "\(prefix)-\(range.start.iso)-bis-\(range.end.iso)"
        }
    }

    private func export(pdf: Bool) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName + (pdf ? ".pdf" : ".csv"))
        let data: Data
        if let report, let category = store.category(categoryID) {
            data = pdf ? CategoryPDFExporter.make(report: report, category: category, period: title, store: store)
                       : Data(report.csv.utf8)
        } else {
            // A month as PDF is the landscape statement (the month close's layout), documented or not.
            if pdf && period == .month {
                let statement = StatementReport.make(month: month, days: store.sortedDays, settings: store.settings,
                                                     homeZone: store.homeZone, previous: store.latestStatement(of: month),
                                                     documentAllDays: true)
                data = StatementPDFExporter.render(statement, settings: store.settings.withCheckColumn(checkChoice), corrections: [])
            } else {
                data = pdf ? PDFExporter.make(title: title, days: days, store: store, periodEnd: range.end)
                           : Data(CSVExport.make(days: days).utf8)
            }
        }
        do {
            try data.write(to: url, options: .atomic)
            file = url
            if pdf { previewURL = url }
            #if DEBUG
            if let dir = ProcessInfo.processInfo.environment["TOKI_EXPORT_DIR"] {
                try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(url.lastPathComponent))
            }
            #endif
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Documentation mode only: the last documented months with the state of their statement.
private struct MonthCloseList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let months = store.listedMonths
        if !months.isEmpty {
            Section {
                ForEach(months, id: \.self) { month in
                    NavigationLink {
                        MonthCloseView(month: month)
                    } label: {
                        let status = store.closeStatus(of: month)
                        let running = store.isRunning(month)
                        LabeledContent {
                            Text(running && store.latestStatement(of: month) == nil ? String(localized: "läuft · Vorschau") : Self.text(status))
                                .foregroundStyle(!running && status.isOverdue ? Theme.negativeText : Theme.secondaryText)
                        } label: {
                            Text(DateText.monthYear(month))
                        }
                    }
                    .accessibilityIdentifier("close-\(month.iso.prefix(7))")
                }
            } header: {
                Text("Monatsabschluss")
            } footer: {
                Text("Arbeitszeitnachweis nach ArbZG für den Arbeitgeber: erstellen, senden, Bestätigung festhalten.")
            }
        }
    }

    static func text(_ status: CloseStatus) -> String {
        switch status {
        case .open(let due): return String(localized: "offen · fällig bis \(DateText.dayMonth(due))")
        case .overdue(nil, let since): return String(localized: "überfällig seit \(DateText.dayMonth(since))")
        case .overdue(let revision?, let since):
            return String(localized: "V\(revision) erstellt · überfällig seit \(DateText.dayMonth(since))")
        case .created(let revision): return String(localized: "V\(revision) erstellt")
        case .sent(let revision, let on): return String(localized: "V\(revision) gesendet \(DateText.dayMonth(on))")
        case .confirmed(let revision, let on): return String(localized: "V\(revision) bestätigt \(DateText.dayMonth(on))")
        case .invalidated: return String(localized: "Bestätigung ungültig")
        }
    }
}
