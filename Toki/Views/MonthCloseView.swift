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
    @State private var confirmKeep = false
    @State private var confirmWithdraw = false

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
            if latest != nil { steps }
            shareButtons
            keepSection
            withdrawSection
            history
        }
        .navigationTitle("Monatsabschluss")
        .quickLookPreview($previewURL)
        .confirmationDialog(String(localized: "Version \((latest?.revision ?? 0) + 1) festhalten?"), isPresented: $confirmKeep,
                            titleVisibility: .visible) {
            Button("Festhalten") { store.createStatement(of: month) }
                .accessibilityIdentifier("confirmKeep")
        } message: {
            Text("Sie wird gespeichert. Zurücknehmen kannst du sie, solange du sie nicht gesendet hast.")
        }
        .confirmationDialog(String(localized: "Version \(latest?.revision ?? 0) zurücknehmen?"), isPresented: $confirmWithdraw,
                            titleVisibility: .visible) {
            Button("Zurücknehmen", role: .destructive) {
                if let removed = store.withdrawLatest(of: month) { autoBackup.forget(removed) }
                files = nil
            }
            .accessibilityIdentifier("confirmWithdraw")
        } message: {
            Text("Der Monat gilt danach wieder als offen. Die Tage bleiben unverändert.")
        }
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
                StepRow(title: String(localized: "Festgehalten"), date: latest.createdAt, id: "createdDate")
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
                Text("Jede festgehaltene Version liegt dauerhaft im Sicherungsordner unter „Nachweise“.")
            } else {
                Text("Jede festgehaltene Version bleibt in Toki gespeichert.")
            }
        }
    }

    /// Statements are filed in the backup folder: one is chosen and the rules keep statements.
    private var archives: Bool {
        autoBackup.isEnabled && (shown?.rules.archiveStatements ?? store.settings.compliance?.currentRules.archiveStatements ?? true)
    }

    private static func day(_ date: Date) -> String { DateText.dayMonth(LocalDate(date: date, calendar: .current)) }

    /// Preview first, then keep: nothing is stored until "festhalten" is confirmed.
    @ViewBuilder private var keepSection: some View {
        if let draft, latest == nil || changed {
            Section {
                if let latest {
                    let days = StatementReport.corrections(old: latest, new: draft, homeZone: store.homeZone).count
                    Text(days == 1 ? String(localized: "Seit Version \(latest.revision) geändert: 1 Tag")
                         : String(localized: "Seit Version \(latest.revision) geändert: \(days) Tage"))
                        .foregroundStyle(Severity.warning.textColor)
                        .accessibilityIdentifier("changedSince")
                }
                CheckColumnPicker(choice: $checkChoice)
                Button {
                    showPreview(of: draft)
                } label: {
                    Label("Vorschau ansehen", systemImage: "eye")
                }
                .accessibilityIdentifier("previewStatement")
                if store.isRunning(month) {
                    Text("Festhalten geht ab dem Monatsende. Bis dahin kannst du die Vorschau ansehen.")
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityIdentifier("runningMonth")
                } else {
                    Button {
                        confirmKeep = true
                    } label: {
                        Label(String(localized: "Als Version \((latest?.revision ?? 0) + 1) festhalten"), systemImage: "checkmark.seal")
                    }
                    .accessibilityIdentifier("createStatement")
                }
            } footer: {
                Text("Erst ansehen, dann festhalten. Bis dahin ist nichts gespeichert.")
            }
        } else if latest != nil {
            Section {
                CheckColumnPicker(choice: $checkChoice)
                Text("Keine Änderungen seit der letzten Version.")
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("noChanges")
            }
        }
    }

    /// Only while the version was not sent: after sending, the month is edited on and kept as the next version.
    @ViewBuilder private var withdrawSection: some View {
        if let latest, latest.sentAt == nil {
            Section {
                Button(role: .destructive) { confirmWithdraw = true } label: {
                    Label(String(localized: "Version \(latest.revision) zurücknehmen"), systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("withdrawStatement")
            }
        }
    }

    /// Versions and what changed between them, folded away: the PDF shows none of it. The change log of
    /// days only matters once a version was sent.
    @ViewBuilder private var history: some View {
        let versions = store.statements(of: month)
        let logged = latest?.sentAt == nil ? [] : store.loggedChanges(in: month)
        if versions.count > 1 || !logged.isEmpty {
            Section {
                DisclosureGroup("Verlauf") {
                    ForEach(versions.reversed(), id: \.revision) { version in
                        LabeledContent(String(localized: "Version \(version.revision)"),
                                       value: version.sentAt.map { String(localized: "gesendet \(Self.day($0))") } ?? Self.day(version.createdAt))
                            .font(.footnote)
                    }
                    if let latest, latest.revision > 1 {
                        ForEach(store.corrections(of: latest), id: \.0) { correction in
                            CorrectionRow(correction: correction, id: "correction-\(correction.0.iso)")
                        }
                    }
                    ForEach(Array(logged.prefix(10).enumerated()), id: \.offset) { _, record in
                        LabeledContent(ChangeText.kind(record) + " · " + DateText.dayMonth(record.date),
                                       value: record.at.formatted(.dateTime.day(.twoDigits).month(.twoDigits).hour().minute()))
                            .font(.footnote)
                    }
                }
                .accessibilityIdentifier("changeLog")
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
        let pdf = StatementPDFExporter.render(draft, settings: store.settings.withCheckColumn(checkChoice), corrections: [])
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
