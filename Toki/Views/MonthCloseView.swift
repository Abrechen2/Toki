import QuickLook
import SwiftUI
import TokiCore

/// Monthly close of a documented month: summary, ArbZG check, the steps created / sent /
/// confirmed with editable dates, sharing of PDF and CSV. Creating freezes the month as the next
/// revision; later edits show up as corrections against the revision before.
struct MonthCloseView: View {
    @Environment(AppStore.self) private var store
    @Environment(AutoBackup.self) private var autoBackup
    let month: LocalDate

    /// The statement as it would be created now; compared with the latest revision.
    @State private var draft: MonthStatement?
    @State private var files: StatementFiles?
    @State private var editing: CloseStep?
    @State private var error: String?
    /// PDF shown in Quick Look: the latest version or a preview of the draft.
    @State private var previewURL: URL?
    /// Check column of this export; nil = as set in Mehr → PDF-Design.
    @State private var checkChoice: StatementDesign.CheckColumn?

    private var latest: MonthStatement? { store.latestStatement(of: month) }
    private var shown: MonthStatement? { latest ?? draft }
    private var changed: Bool {
        guard let latest, let draft else { return false }
        return store.hasChanges(since: latest, draft: draft)
    }

    var body: some View {
        List {
            if let shown {
                MonthCloseSummary(statement: shown, status: store.closeStatus(of: month))
                warnings
                MonthCloseCheck(statement: shown)
            }
            automaticReview
            steps
            shareButtons
            if let latest, changed, let draft { pendingChanges(latest, draft) }
            if let latest, latest.revision > 1 { correctionsSection(latest) }
            changeLog
            actions
        }
        .navigationTitle("Monatsabschluss")
        .quickLookPreview($previewURL)
        .task(id: store.revision) { draft = store.draftStatement(of: month) }
        // Sent and confirmed dates do not change the files.
        .task(id: FilesKey(revision: latest?.revision, check: checkChoice)) { if let latest { prepareFiles(latest) } }
        .sheet(item: $editing) { step in
            CloseStepSheet(step: step, statement: latest) { date, note in
                switch step {
                case .sent: store.markSent(month, at: date)
                case .confirmed: store.markConfirmed(month, at: date, note: note)
                }
            }
        }
        .alert("Export fehlgeschlagen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    @ViewBuilder private var warnings: some View {
        if let latest, latest.isInvalidated || autoBackup.archiveWarning(for: latest) != nil {
            Section {
                if let date = latest.invalidatedBy {
                    Label("Bestätigung ungültig – neu senden (\(DateText.dayMonth(date)) wurde geändert)",
                          systemImage: "exclamationmark.arrow.circlepath")
                        .foregroundStyle(Severity.violation.textColor)
                        .accessibilityIdentifier("invalidated")
                }
                if let date = latest.settingsChangedOn {
                    Label("Bestätigung ungültig – neu senden (Einstellungen geändert am \(DateText.dayMonth(date)))",
                          systemImage: "exclamationmark.arrow.circlepath")
                        .foregroundStyle(Severity.violation.textColor)
                        .accessibilityIdentifier("invalidatedBySettings")
                }
                if let warning = autoBackup.archiveWarning(for: latest) {
                    Text(warning)
                        .foregroundStyle(Severity.warning.textColor)
                        .accessibilityIdentifier("archiveWarning")
                }
            }
        }
    }

    /// Automatic entries are not warned about on each day; they are confirmed here once per month.
    @ViewBuilder private var automaticReview: some View {
        let pending = store.pendingAutomatic(in: month)
        if pending > 0 {
            Section {
                Label("Automatische Einträge noch nicht bestätigt: \(pending)", systemImage: "location.fill")
                    .foregroundStyle(Severity.warning.textColor)
                    .accessibilityIdentifier("pendingAutomatic")
                Button {
                    store.confirmAutomatic(in: month)
                } label: {
                    Label("Alles geprüft – bestätigen", systemImage: "checkmark.circle")
                }
                .accessibilityIdentifier("confirmAllAutomatic")
            } footer: {
                Text("Bestätigt alle Einträge per Ort, Vorschläge aus dem Wochenplan und automatischen Pausen dieses Monats. Danach steht im Nachweis kein „unbestätigt“ mehr.")
            }
        }
    }

    private var steps: some View {
        Section {
            if let latest {
                Text("Version \(latest.revision)")
                    .font(.headline)
                    .accessibilityIdentifier("statementVersion")
                StepRow(title: String(localized: "PDF + CSV erstellt"), date: latest.createdAt, id: "createdDate")
                if let sent = latest.sentAt {
                    StepRow(title: String(localized: "An Arbeitgeber gesendet"), date: sent, id: "sentDate") { editing = .sent }
                } else {
                    StepButton(title: String(localized: "An Arbeitgeber gesendet"), action: String(localized: "Heute gesendet"),
                               id: "markSent") { store.markSent(month, at: Date()) }
                }
                if let confirmed = latest.confirmedAt {
                    StepRow(title: String(localized: "Vom Arbeitgeber bestätigt"), date: confirmed, id: "confirmedDate",
                            note: latest.confirmationNote) { editing = .confirmed }
                } else {
                    StepButton(title: String(localized: "Vom Arbeitgeber bestätigt"), action: String(localized: "Bestätigt …"),
                               id: "markConfirmed") { editing = .confirmed }
                }
            } else {
                Text("Noch nicht erstellt").foregroundStyle(Theme.secondaryText)
            }
        } header: {
            Text("Ablauf")
        } footer: {
            // Names the backup folder only when statements really go there.
            if archives {
                Text("Jede Version wird dauerhaft im Sicherungsordner unter „Nachweise“ abgelegt. Spätere Änderungen erscheinen als Korrektur (alt → neu) in der nächsten Version.")
            } else {
                Text("Jede Version bleibt in Toki gespeichert. Spätere Änderungen erscheinen als Korrektur (alt → neu) in der nächsten Version.")
            }
        }
    }

    /// Statements are filed in the backup folder: one is chosen and the rules keep statements.
    private var archives: Bool {
        autoBackup.isEnabled && (shown?.rules.archiveStatements ?? store.settings.compliance?.currentRules.archiveStatements ?? true)
    }

    private func pendingChanges(_ latest: MonthStatement, _ draft: MonthStatement) -> some View {
        Section {
            Text("Geändert seit Version \(latest.revision)")
                .foregroundStyle(Severity.warning.textColor)
                .accessibilityIdentifier("changedSince")
            ForEach(StatementReport.corrections(old: latest, new: draft, homeZone: store.homeZone), id: \.0) { correction in
                CorrectionRow(correction: correction, id: "pending-\(correction.0.iso)")
            }
        } footer: {
            Text("Erstelle eine neue Version und sende sie erneut.")
        }
    }

    private func correctionsSection(_ latest: MonthStatement) -> some View {
        let corrections = store.corrections(of: latest)
        return Section("Korrekturen gegenüber Version \(latest.revision - 1)") {
            if corrections.isEmpty { Text("keine Änderungen an Tagen").foregroundStyle(Theme.secondaryText) }
            ForEach(corrections, id: \.0) { correction in
                CorrectionRow(correction: correction, id: "correction-\(correction.0.iso)")
            }
        }
    }

    /// Days of this month changed after they had ended, as the change log recorded them.
    @ViewBuilder private var changeLog: some View {
        let logged = store.loggedChanges(in: month)
        if !logged.isEmpty {
            Section("Nachträgliche Änderungen") {
                ForEach(Array(logged.prefix(10).enumerated()), id: \.offset) { _, record in
                    LabeledContent(ChangeText.kind(record) + " · " + DateText.dayMonth(record.date),
                                   value: record.at.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().hour().minute()))
                }
            }
            .accessibilityIdentifier("changeLog")
        }
    }

    /// "Version n erstellen" only when there is something new; otherwise a grey note instead of
    /// a button that looks tappable.
    private var actions: some View {
        Section {
            CheckColumnPicker(choice: $checkChoice)
            if latest != nil && !changed {
                Text("Keine Änderungen seit der letzten Version.")
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("noChanges")
            } else {
                Button {
                    store.createStatement(of: month)
                } label: {
                    Label(latest == nil ? String(localized: "Nachweis erstellen")
                          : String(localized: "Version \((latest?.revision ?? 0) + 1) erstellen"), systemImage: "doc.badge.plus")
                }
                .accessibilityIdentifier("createStatement")
                if let draft {
                    Button {
                        showPreview(of: draft)
                    } label: {
                        Label("Vorschau ansehen", systemImage: "eye")
                    }
                    .accessibilityIdentifier("previewStatement")
                }
            }
        }
    }

    @ViewBuilder private var shareButtons: some View {
        if let files {
            Section {
                Button {
                    previewURL = files.pdf
                } label: {
                    Label("PDF ansehen", systemImage: "doc.text.magnifyingglass")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(Theme.accent)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("viewStatement")
                HStack(spacing: 10) {
                    ShareLink(item: files.pdf) {
                        Text("PDF teilen").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .foregroundStyle(.white)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("shareStatement")
                    ShareLink(item: files.csv) {
                        Text("CSV").frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .foregroundStyle(Theme.accent)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("shareStatementCSV")
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
    }

    /// The draft as it would be created now, as a PDF in the temporary folder; nothing is stored.
    private func showPreview(of draft: MonthStatement) {
        let corrections = latest.map { StatementReport.corrections(old: $0, new: draft, homeZone: store.homeZone) } ?? []
        let pdf = StatementPDFExporter.render(draft, settings: store.settings.withCheckColumn(checkChoice), corrections: corrections)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(String(localized: "Vorschau") + " " + draft.fileName(extension: "pdf"))
        do {
            try pdf.write(to: url, options: .atomic)
            previewURL = url
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// PDF and CSV of `statement` in the temporary folder for sharing, and the PDF in the archive.
    private func prepareFiles(_ statement: MonthStatement) {
        let pdf = StatementPDFExporter.render(statement, settings: store.settings.withCheckColumn(checkChoice),
                                              corrections: store.corrections(of: statement))
        let csv = Data(CSVExport.statement(statement).utf8)
        let folder = FileManager.default.temporaryDirectory
        let pdfURL = folder.appendingPathComponent(statement.fileName(extension: "pdf"))
        let csvURL = folder.appendingPathComponent(statement.fileName(extension: "csv"))
        do {
            try pdf.write(to: pdfURL, options: .atomic)
            try csv.write(to: csvURL, options: .atomic)
            files = StatementFiles(pdf: pdfURL, csv: csvURL)
            #if DEBUG
            if let dir = ProcessInfo.processInfo.environment["TOKI_EXPORT_DIR"] {
                try? pdf.write(to: URL(fileURLWithPath: dir).appendingPathComponent(pdfURL.lastPathComponent))
                try? csv.write(to: URL(fileURLWithPath: dir).appendingPathComponent(csvURL.lastPathComponent))
            }
            #endif
        } catch {
            files = nil
            self.error = error.localizedDescription
        }
        autoBackup.archive(statement, pdf: pdf)
    }
}

struct StatementFiles: Equatable {
    let pdf: URL
    let csv: URL
}

/// Re-render the PDF files when the version or the check column choice changes.
private struct FilesKey: Hashable {
    let revision: Int?
    let check: StatementDesign.CheckColumn?
}
