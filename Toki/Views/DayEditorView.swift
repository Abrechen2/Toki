import SwiftUI
import TokiCore

/// Sheet for one day: entries, frozen target, vacation credit, overtime correction.
struct DayEditorView: View {
    @Environment(AppStore.self) var store
    @Environment(\.dismiss) var dismiss
    let date: LocalDate

    @State var record: DayRecord?
    @State private var editing: EntryEditing?
    @State private var creditOn = false
    @State private var creditDays = 1.0
    @State private var correctionDays = 0.0
    @State private var correctionNote = ""
    @State private var creditNote = ""
    /// The preset (or typed times) booked from the quick section; counted as used on save.
    @State var applied: AppliedPreset?
    @State private var confirmingDiscard = false
    @State private var addingBreak = false
    @State private var splittingTravel = false
    @State var choosingRest = false
    @FocusState private var findingsFocus: FindingsField?
    /// ArbZG check of the day as it would be saved, recomputed (debounced) when the preview changes.
    @State var check = DayCheckResult()
    @State private var findingsLoaded = false
    /// The day as it was when the editor opened: decides which legacy sections a documented day shows,
    /// so a section does not vanish while its value is stepped to zero.
    @State var opened: DayRecord?

    var body: some View {
        NavigationStack {
            Form {
                if let record {
                    sentMonthNotice
                    if documented {
                        // The empty day shows quick entry instead of the summary and the checks.
                        if record.entries.isEmpty {
                            quickEntry
                        } else {
                            appliedBanner(record)
                            DocumentedSummarySection(record: previewRecord(record))
                                .task(id: previewRecord(record)) { await refreshFindings() }
                            findingsCard(record)
                        }
                        TimelineSection(record: recordBinding(record), edit: { editing = EntryEditing(entry: $0, isNew: false) },
                                        addBlock: { editing = EntryEditing(entry: newBlock(record), isNew: true) },
                                        addBreak: { addingBreak = true },
                                        addDayType: { editing = EntryEditing(entry: newEntry($0), isNew: true) },
                                        addCategory: { editing = EntryEditing(entry: newCategoryEntry($0), isNew: true) },
                                        asksForTravel: check.findings.contains { $0.code == .travelQuestion },
                                        restAfter: check.restAfter)
                        endAdjust(record)
                        if !record.entries.isEmpty && !check.findings.contains(where: { $0.code == .travelQuestion }) {
                            DayChecklistSection(passed: check.passed, hints: check.findings.filter { $0.severity == .hint },
                                                legalWorkSeconds: store.legalWork(previewRecord(record)))
                        }
                    } else {
                        if record.entries.isEmpty {
                            quickEntry
                        }
                        appliedBanner(record)
                        summary(record)
                        entriesSection(record)
                        endAdjust(record)
                    }
                    // Documented days show only summary, findings, timeline and checks; the legacy
                    // sections stay for days that already use them.
                    tripSection
                    if !documented || opened?.credit != nil { creditSection }
                    if !documented || opened?.vacationCorrection != nil { correctionSection }
                    if !documented || opened?.adjustmentSeconds ?? 0 != 0 { targetSection }
                    SaveAsPresetSection(record: previewRecord(record))
                }
            }
            .compactTitle(DateText.title(date), subtitle: record.flatMap(subtitle))
            // A quick entry is only in the sheet until Sichern: swiping down or Abbrechen asks first.
            .interactiveDismissDisabled(hasUnsavedQuickEntry)
            .alert("Eintrag verwerfen?", isPresented: $confirmingDiscard) {
                Button("Verwerfen", role: .destructive) { dismiss() }
                Button("Weiter bearbeiten", role: .cancel) {}
            } message: {
                Text("Der Tag ist noch nicht gesichert.")
            }
            .onChange(of: record?.entries) { _, entries in
                // Any change other than the chips ends the quick entry: no undo, no use count.
                if let applied, entries != applied.result.entries { self.applied = nil }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        if hasUnsavedQuickEntry { confirmingDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }.disabled(!canSave)
                }
            }
            .sheet(item: $editing) { editing in
                if documented && TimelineBlock.isBlock(editing.entry) {
                    BlockEditorView(date: date, entry: editing.entry, isNew: editing.isNew) { result in
                        apply(result, isNew: editing.isNew)
                    }
                } else {
                    EntryEditorView(date: date, entry: editing.entry, isNew: editing.isNew, documented: documented) { result in
                        apply(result, isNew: editing.isNew)
                    }
                }
            }
            .sheet(isPresented: $addingBreak) {
                if let record {
                    BreakEditorView(record: record, preferredStart: store.settings.compliance?.version(on: date)?.rules.autoBreakStartSeconds) {
                        self.record = $0
                    }
                }
            }
            .sheet(isPresented: $splittingTravel) {
                if let record {
                    TravelSplitView(record: record) { self.record = $0 }
                }
            }
            .sheet(isPresented: $choosingRest) {
                ReplacementRestSheet(date: date) { dismiss() }
            }
            .onAppear(perform: load)
        }
    }

    /// Not blocking: the employer already has this month, so a change becomes a correction.
    @ViewBuilder private var sentMonthNotice: some View {
        if let handedIn = store.settings.handedInStatement(covering: date, homeZone: store.homeZone) {
            let month = DateText.monthYear(handedIn.month), day = DateText.dayMonth(handedIn.on)
            Section {
                Label {
                    if handedIn.confirmed {
                        Text("Der Nachweis für \(month) wurde am \(day) bestätigt. Änderungen erscheinen im nächsten Abschluss als Korrektur.")
                    } else {
                        Text("Der Nachweis für \(month) wurde am \(day) gesendet. Änderungen erscheinen im nächsten Abschluss als Korrektur.")
                    }
                } icon: {
                    Image(systemName: "info.circle")
                }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("sentMonthNotice")
            }
        }
    }

    private func summary(_ record: DayRecord) -> some View {
        let preview = previewRecord(record)
        return Section("Zusammenfassung Tag") {
            HStack {
                // An empty day counts no target yet; the schedule's target shows as a preview.
                let target = store.target(preview)
                StatTile(title: "Soll", value: HoursFormat.plain(target),
                         caption: preview.entries.isEmpty && target == 0 && preview.targetSeconds > 0
                            ? String(localized: "Wochenplan \(HoursFormat.plain(preview.targetSeconds))") : nil)
                StatTile(hours: store.actualHours([preview]), title: "Ist")
                StatTile(title: "Überstunden", value: HoursFormat.signed(store.overtime(preview)),
                         color: Theme.overtimeColor(store.overtime(preview)))
            }
            if creditOn {
                Text("Gutschrift: +1 Urlaubstag, der Tag zählt 0 Überstunden.")
                    .font(.caption).foregroundStyle(Theme.positiveText)
            }
        }
    }

    private func entriesSection(_ record: DayRecord) -> some View {
        Section("Einträge") {
            ForEach(record.entries) { entry in
                Button { editing = EntryEditing(entry: entry, isNew: false) } label: {
                    EntrySummary(entry: entry).foregroundStyle(.primary)
                }
                if entry.isUnconfirmedAutomatic, let reasons = entry.origin?.uncertain, !reasons.isEmpty, entry.endSeconds != nil {
                    Button {
                        if let index = self.record?.entries.firstIndex(where: { $0.id == entry.id }) {
                            self.record?.entries[index].confirm(keepProvenance: store.settings.compliance?.documents(date) == true)
                        }
                    } label: {
                        Label("Passt so", systemImage: "checkmark.circle")
                    }
                    .accessibilityIdentifier("confirmEntry")
                }
            }
            .onDelete { offsets in self.record?.entries.remove(atOffsets: offsets) }
            Menu {
                ForEach(EntryKind.legacyPickable, id: \.self) { kind in
                    Button { editing = EntryEditing(entry: newEntry(kind), isNew: true) } label: {
                        Label(kind.localizedName, systemImage: kind.symbol)
                    }
                }
            } label: {
                Label("Eintrag hinzufügen", systemImage: "plus")
            }
        }
    }

    private var tripSection: some View {
        Section {
            Toggle("Dienstreise", isOn: Binding(get: { record?.isTrip ?? false }, set: { record?.isTrip = $0 }))
                .accessibilityIdentifier("tripToggle")
        } footer: {
            Text("Das Ziel steht in der Bemerkung des Eintrags. Aufeinanderfolgende Tage mit Dienstreise werden in Liste und PDF zu einer Reise zusammengefasst.")
        }
    }

    private var creditSection: some View {
        Section {
            Toggle(creditDays == 1 ? String(localized: "Urlaubstag-Gutschrift (+1 Tag)")
                   : String(localized: "Urlaubstag-Gutschrift (+\(HoursFormat.days(creditDays)) Tage)"), isOn: $creditOn)
            if creditOn {
                TextField("Grund (Pflicht), z. B. Wochenend-Einsatz", text: $creditNote)
            }
        } header: {
            Text("Gutschrift")
        } footer: {
            Text("Für Tage, an denen du einen ganzen Urlaubstag zusätzlich bekommst. Erfasste Stunden bleiben sichtbar, zählen aber nicht als Überstunden.")
        }
    }

    /// Explicit change of the vacation balance, e.g. to match the official vacation card.
    private var correctionSection: some View {
        Section {
            Stepper(value: $correctionDays, in: -60...60, step: 0.5) {
                LabeledContent("Urlaubstage", value: (correctionDays > 0 ? "+" : "") + HoursFormat.days(correctionDays))
            }
            .accessibilityIdentifier("vacationCorrection")
            if correctionDays != 0 {
                TextField("Grund (Pflicht), z. B. laut Urlaubskarte", text: $correctionNote)
                    .accessibilityIdentifier("vacationCorrectionNote")
            }
        } header: {
            Text("Korrektur Urlaubskonto")
        } footer: {
            Text("Nur für Abweichungen, die sich nicht aus Einträgen ergeben, etwa eine Korrektur durch den Arbeitgeber.")
        }
    }

    private var canSave: Bool {
        let creditOK = !creditOn || !creditNote.trimmingCharacters(in: .whitespaces).isEmpty
        let correctionOK = correctionDays == 0 || !correctionNote.trimmingCharacters(in: .whitespaces).isEmpty
        return creditOK && correctionOK
    }

    private var targetSection: some View {
        Section {
            Stepper(value: targetBinding, in: 0...(12 * 3600), step: 900) {
                LabeledContent("Sollstunden Tag", value: HoursFormat.plain(record?.targetSeconds ?? 0))
            }
            Stepper(value: adjustmentBinding, in: -(24 * 3600)...(24 * 3600), step: 900) {
                LabeledContent("Korrektur Überstunden", value: HoursFormat.signed(record?.adjustmentSeconds ?? 0))
            }
        } header: {
            Text("Soll und Korrektur")
        } footer: {
            Text("Das Soll wird pro Tag gespeichert; spätere Änderungen am Wochenplan ändern vergangene Tage nicht.")
        }
    }

    private var targetBinding: Binding<Int> {
        Binding(get: { record?.targetSeconds ?? 0 }, set: { record?.targetSeconds = $0 })
    }

    private var adjustmentBinding: Binding<Int> {
        Binding(get: { record?.adjustmentSeconds ?? 0 }, set: { record?.adjustmentSeconds = $0 })
    }

    /// ArbZG findings of the day as it would be saved; shown only when there are any.
    @ViewBuilder private func findingsCard(_ record: DayRecord) -> some View {
        if check.findings.contains(where: { $0.severity != .hint }) || needsBasis {
            FindingsCard(findings: check.findings,
                         legalWorkSeconds: store.legalWork(previewRecord(record)),
                         review: reviewBinding, focus: $findingsFocus,
                         markTravel: { splittingTravel = true })
        }
    }

    /// Checks the preview off the main actor: at once when the sheet opens, then 0.3 s after the
    /// last change, so typing a reason does not run the checks on every keystroke.
    private func refreshFindings() async {
        guard let record else { return }
        if findingsLoaded {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
        }
        let preview = previewRecord(record)
        var all = store.days
        all[date] = preview.isBlank ? nil : preview
        let settings = store.settings, date = self.date
        let found = await Task.detached(priority: .userInitiated) {
            AppStore.check(date, days: all, settings: settings, now: Date())
        }.value
        guard !Task.isCancelled else { return }
        check = found
        findingsLoaded = true
    }

    /// Sunday or holiday work keeps the basis field even when only hints remain.
    private var needsBasis: Bool {
        check.findings.contains { [.sundayWork, .holidayWork, .missingLegalBasis].contains($0.code) }
    }

    private var reviewBinding: Binding<DayReview> {
        Binding(get: { record?.review ?? DayReview() }, set: { record?.review = $0 })
    }

    func previewRecord(_ record: DayRecord) -> DayRecord {
        var copy = record
        // An untouched review is not stored, so the day stays blank when nothing else is recorded.
        if copy.review == DayReview() { copy.review = nil }
        copy.credit = creditOn ? Credit(note: creditNote, days: creditDays) : nil
        copy.vacationCorrection = correctionDays == 0 ? nil : VacationCorrection(days: correctionDays, note: correctionNote)
        return copy
    }

    /// Documented days show the timeline instead of the quick section and the plain entry list.
    var documented: Bool { store.settings.compliance?.documents(date) == true }

    private func recordBinding(_ fallback: DayRecord) -> Binding<DayRecord> {
        Binding(get: { record ?? fallback }, set: { record = $0 })
    }

    /// A new block starts where the last one ended, or at the schedule's start; it is written down now,
    /// in the iPhone's zone.
    private func newBlock(_ record: DayRecord) -> TimeEntry {
        let template = store.settings.schedule(on: date).workEntry(for: date)
        let lastEnd = TimelineRow.rows(for: record, home: store.homeZone).compactMap { row -> Date? in
            if case .block(let block) = row { return block.end }
            return nil
        }.max()
        let start = lastEnd.map { Timeline.seconds(of: $0, on: date, zone: .current) } ?? template.startSeconds ?? 8 * 3600
        let end = lastEnd == nil ? (template.endSeconds ?? start + 3600) : start + 3600
        var entry = TimeEntry(kind: .work, startSeconds: start, endSeconds: end)
        entry.details = EntryDetails(startZoneID: TimeZone.current.identifier, recordedAt: Date())
        return entry
    }

    /// A timed entry of `category` with the day's default times; the category decides whether it counts.
    private func newCategoryEntry(_ category: EntryCategory) -> TimeEntry {
        var entry = newEntry(.work)
        entry.assign(category)
        return entry
    }

    private func newEntry(_ kind: EntryKind) -> TimeEntry {
        switch kind {
        case .work: return store.settings.schedule(on: date).workEntry(for: date)
        case .appointment: return TimeEntry(kind: .appointment, startSeconds: 10 * 3600, endSeconds: 11 * 3600)
        default: return TimeEntry(kind: kind)
        }
    }

    private func apply(_ entry: TimeEntry, isNew: Bool) {
        guard var current = record else { return }
        if isNew {
            current.entries.append(entry)
        } else if let index = current.entries.firstIndex(where: { $0.id == entry.id }) {
            current.entries[index] = entry
        }
        record = current
    }

    private func load() {
        guard record == nil else { return }
        let day = store.day(date)
        record = day
        opened = day
        creditOn = day.credit != nil
        creditDays = day.credit?.days ?? 1
        correctionDays = day.vacationCorrection?.days ?? 0
        correctionNote = day.vacationCorrection?.note ?? ""
        creditNote = day.credit?.note ?? ""
    }

    private func save() {
        guard let record else { return }
        store.save(previewRecord(record))
        if !store.lastSaveFailed, let source = applied?.source { store.recordPresetUse(source) }
        store.showToast(String(localized: "Gespeichert"))
        dismiss()
    }
}

struct EntryEditing: Identifiable {
    let entry: TimeEntry
    let isNew: Bool
    var id: UUID { entry.id }
}
