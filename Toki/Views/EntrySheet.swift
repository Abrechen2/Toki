import SwiftUI
import TokiCore

/// What the entry sheet hands back: the entry, the day's trip flag and further days to book it on.
struct EntrySheetResult {
    var entry: TimeEntry
    var isTrip: Bool
    var extraDates: [LocalDate]
}

/// The one sheet that creates and edits every kind of entry: work, travel, business meal, doctor's
/// appointment and the whole-day types. Create and edit show the same sections in the same order;
/// only the title, the status line at the top and the delete button differ.
struct EntrySheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let date: LocalDate
    let isNew: Bool
    let documented: Bool
    let original: TimeEntry
    /// The day as it would be saved with this entry (nil = without it) and the given trip flag.
    let previewDay: (TimeEntry?, Bool) -> DayRecord
    let dayHasEntries: Bool
    let onSave: (EntrySheetResult) -> Void
    var onDelete: () -> Void = {}
    var onApplyPreset: (WorkPreset, PresetSource?, String) -> Void = { _, _, _ in }
    var onChooseRest: () -> Void = {}
    var onSplit: () -> Void = {}

    @State private var entry: TimeEntry
    @State private var openEnd: Bool
    @State private var isTrip: Bool
    @State private var rangeOn = false
    @State private var rangeEnd: LocalDate
    @State private var check = DayCheckResult()

    init(date: LocalDate, isNew: Bool, documented: Bool, entry: TimeEntry, startsAsTrip: Bool, dayHasEntries: Bool,
         previewDay: @escaping (TimeEntry?, Bool) -> DayRecord, onSave: @escaping (EntrySheetResult) -> Void,
         onDelete: @escaping () -> Void = {}, onApplyPreset: @escaping (WorkPreset, PresetSource?, String) -> Void = { _, _, _ in },
         onChooseRest: @escaping () -> Void = {}, onSplit: @escaping () -> Void = {}) {
        self.date = date
        self.isNew = isNew
        self.documented = documented
        self.original = entry
        self.dayHasEntries = dayHasEntries
        self.previewDay = previewDay
        self.onSave = onSave
        self.onDelete = onDelete
        self.onApplyPreset = onApplyPreset
        self.onChooseRest = onChooseRest
        self.onSplit = onSplit
        var prepared = entry
        if documented && prepared.kind.hasTimes && prepared.kind != .appointment && prepared.details == nil {
            prepared.details = EntryDetails()
        }
        _entry = State(initialValue: prepared)
        _openEnd = State(initialValue: !isNew && entry.kind.hasTimes && entry.endSeconds == nil)
        _isTrip = State(initialValue: startsAsTrip)
        _rangeEnd = State(initialValue: date.adding(days: 1))
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew { templateSection } else { originSection }
                kindSection
                if entry.kind.hasTimes {
                    timeSection
                    if hasPause { pauseSection }
                    detailsSection
                } else {
                    daySection
                }
                effectSection
                wholeDaySection
                if !isNew { entryActionsSection }
            }
            .navigationTitle(isNew ? "Neuer Eintrag" : "Eintrag bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Eintragen" : "Sichern", action: save)
                        .disabled(breakProblem != nil)
                        .accessibilityIdentifier("blockSave")
                }
            }
            .task(id: previewKey) { await refreshCheck() }
        }
    }

    // MARK: Status

    @ViewBuilder private var templateSection: some View {
        let suggestions = dayHasEntries ? [] : store.presetSuggestions(for: date)
        if !suggestions.isEmpty {
            Section {
                ForEach(suggestions, id: \.source) { suggestion in
                    let title = PresetText.title(suggestion.source, preset: suggestion.preset)
                    Button {
                        onApplyPreset(suggestion.preset, suggestion.source, title)
                        dismiss()
                    } label: {
                        Label(title, systemImage: PresetText.symbol(suggestion.source, preset: suggestion.preset))
                    }
                    .accessibilityIdentifier("sheetPreset")
                }
            } header: {
                Text("Tagesvorlage")
            } footer: {
                Text("Eine Vorlage füllt den ganzen Tag, auch mit mehreren Blöcken.")
            }
        }
    }

    private var originSection: some View {
        Section("Herkunft") {
            if let origin = entry.origin {
                Label(origin.source == .template ? String(localized: "Vorschlag aus dem Wochenplan") : String(localized: "Automatisch per Ort"),
                      systemImage: origin.source == .template ? "calendar.badge.clock" : "location.fill")
                if entry.isUnconfirmedAutomatic {
                    Button("Passt so") { entry.confirm(keepProvenance: documented) }
                        .accessibilityIdentifier("confirmEntry")
                }
            } else {
                Text("Von Hand eingetragen").foregroundStyle(Theme.secondaryText)
            }
        }
    }

    // MARK: Kind

    private struct KindChip: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let selected: Bool
        let action: () -> Void
    }

    private var isMeal: Bool { entry.kind == .work && entry.details?.isBusinessMeal == true }

    private var chips: [KindChip] {
        func chip(_ id: String, _ kind: EntryKind, meal: Bool = false, selected: Bool) -> KindChip {
            KindChip(id: id, title: meal ? String(localized: "Geschäftsessen") : (kind == .passiveTravel ? String(localized: "Reise") : kind.name(documented: documented)),
                     symbol: meal ? "fork.knife" : kind.symbol, selected: selected, action: { select(kind, meal: meal) })
        }
        if entry.kind.hasTimes {
            var list = [
                chip("work", .work, selected: (entry.kind == .work || entry.kind == .separateTime) && !isMeal),
                chip("travel", .passiveTravel, selected: entry.kind == .passiveTravel),
            ]
            if documented { list.append(chip("meal", .work, meal: true, selected: isMeal)) }
            list.append(chip("appointment", .appointment, selected: entry.kind == .appointment))
            return list
        }
        var kinds: [EntryKind] = [.vacation, .sick, .childSick, .publicHoliday, .specialLeave, .overtimeReduction]
        if documented && (isNew || entry.kind == .replacementRest) { kinds.append(.replacementRest) }
        return kinds.map { chip($0.rawValue, $0, selected: entry.kind == $0) }
    }

    private var kindSection: some View {
        Section {
            Picker("Art", selection: Binding(get: { entry.kind.hasTimes }, set: { timed in select(timed ? .work : .vacation) })) {
                Text("Zeitblock").tag(true)
                Text("Ganzer Tag").tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("kindGroup")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(chips) { chip in
                    Button(action: chip.action) {
                        Label(chip.title, systemImage: chip.symbol)
                            .font(.subheadline.weight(chip.selected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .padding(.horizontal, 6)
                            .background(chip.selected ? Theme.accent : Color.secondary.opacity(0.18), in: Capsule())
                            .foregroundStyle(chip.selected ? Color.black : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chip.selected ? .isSelected : [])
                    .accessibilityIdentifier("kind-\(chip.id)")
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            if !isNew, !lostFields.isEmpty {
                Label("Art geändert: \(lostFieldNames) werden beim Sichern entfernt.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.warningText)
                    .accessibilityIdentifier("kindChangeWarning")
            }
        } header: {
            Text("Art")
        } footer: {
            Text(effectText)
        }
    }

    private var defaultTimes: (start: Int, end: Int) {
        let template = store.settings.schedule(on: date).workEntry(for: date)
        return (template.startSeconds ?? 8 * 3600, template.endSeconds ?? 16 * 3600)
    }

    private func select(_ kind: EntryKind, meal: Bool = false) {
        if kind == .replacementRest && isNew {
            onChooseRest()
            dismiss()
            return
        }
        let times = kind == .appointment ? (start: 10 * 3600, end: 11 * 3600) : defaultTimes
        var next = EntryDraft.changingKind(entry, to: kind, defaultTimes: times)
        if kind == .work && documented {
            if next.details == nil { next.details = EntryDetails() }
            next.details?.isBusinessMeal = meal
        }
        entry = next
        if !next.kind.hasTimes || kind == .appointment { openEnd = false }
    }

    private var lostFields: [EntryDraft.LostField] { EntryDraft.lostFields(original, to: entry.kind) }

    private var lostFieldNames: String {
        lostFields.map { field -> String in
            switch field {
            case .times: return String(localized: "Zeiten")
            case .breaks: return String(localized: "Pausen")
            case .place: return String(localized: "Ort")
            case .job: return String(localized: "Kunde und Tätigkeit")
            case .category: return String(localized: "Kategorie")
            case .origin: return String(localized: "die automatische Herkunft")
            }
        }.joined(separator: ", ")
    }

    private var effectText: String {
        switch entry.kind {
        case .work, .separateTime:
            if entry.kind == .separateTime { return String(localized: "Getrennte Zeit: zählt nicht für Soll und Überstunden.") }
            return isMeal ? String(localized: "Dienstliches Geschäftsessen zählt immer als Arbeitszeit.")
                : String(localized: "Zählt als Arbeitszeit und für das Zeitkonto.")
        case .passiveTravel:
            return entry.details?.countsAsLegalWork == true
                ? String(localized: "Reise als Arbeit: zählt nach ArbZG und für das Zeitkonto.")
                : String(localized: "Passive Reise: wird nach den Regeln des Arbeitgebers gutgeschrieben, ist keine Arbeitszeit nach ArbZG.")
        case .appointment: return String(localized: "Bezahlt: senkt das Soll des Tages um die Dauer, keine Minusstunden. Keine Arbeitszeit.")
        case .vacation: return String(localized: "Ganzer Tag Urlaub: Soll 0, der Urlaubsanspruch sinkt.")
        case .sick, .childSick: return String(localized: "Krank: Soll 0, keine Minusstunden.")
        case .publicHoliday: return String(localized: "Feiertag: Soll 0.")
        case .specialLeave: return String(localized: "Sonderurlaub: Soll 0.")
        case .overtimeReduction: return String(localized: "Überstundenabbau: das Tagessoll wird vom Konto abgezogen.")
        case .replacementRest: return String(localized: "Ersatzruhetag nach Sonntags- oder Feiertagsarbeit, mit Frist.")
        }
    }

    // MARK: Time

    private var startZone: TimeZone {
        entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? store.homeZone
    }

    private var endZone: TimeZone { entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone }

    private func time(_ path: WritableKeyPath<TimeEntry, Int?>) -> Binding<Date> {
        TimeOfDay.binding(Binding(get: { entry[keyPath: path] ?? 8 * 3600 }, set: { entry[keyPath: path] = $0 }), on: date)
    }

    private var normalizedEntry: TimeEntry { EntryDraft.normalized(entry, on: date, homeZone: store.homeZone, openEnd: openEnd) }

    private var durationSeconds: Int {
        let result = normalizedEntry
        guard let start = result.startSeconds, let end = result.endSeconds else { return 0 }
        let from = Timeline.instant(start, on: date, zone: startZone)
        let to = Timeline.instant(end, on: date, zone: endZone)
        return max(0, Int(to.timeIntervalSince(from)) - result.breakSeconds)
    }

    private var showsZones: Bool { documented && entry.kind != .appointment }

    private var timeSection: some View {
        Section("Zeit") {
            DatePicker("Beginn", selection: time(\.startSeconds), displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("blockStart")
            if showsZones {
                zoneLink("Zeitzone Beginn", zone: startZone, id: "blockStartZone") { entry.details?.startZoneID = $0.identifier }
            }
            if entry.kind != .appointment {
                Toggle("Ende offen (läuft noch)", isOn: $openEnd).accessibilityIdentifier("blockOpenEnd")
            }
            if !openEnd {
                DatePicker("Ende", selection: time(\.endSeconds), displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("blockEnd")
                if showsZones {
                    zoneLink("Zeitzone Ende", zone: endZone, id: "blockEndZone") { entry.details?.endZoneID = $0.identifier }
                }
                LabeledContent("Dauer", value: StatementFormat.hours(durationSeconds))
            }
        }
    }

    private func zoneLink(_ title: LocalizedStringKey, zone: TimeZone, id: String, set: @escaping (TimeZone) -> Void) -> some View {
        NavigationLink {
            ZonePickerView(selected: zone.identifier) { set($0) }
        } label: {
            LabeledContent(title, value: "\(ZoneText.short(zone)) · \(zone.identifier)")
        }
        .accessibilityIdentifier(id)
    }

    // MARK: Pause

    private var hasPause: Bool { entry.kind == .work || entry.kind == .separateTime }

    private var breakProblem: BreakProblem? { normalizedEntry.breakProblem(on: date, homeZone: store.homeZone) }

    @ViewBuilder private var pauseSection: some View {
        if documented {
            BlockBreaksSection(entry: $entry, date: date, problem: breakProblem)
        } else {
            Section("Pause") {
                HStack(spacing: 8) {
                    ForEach([0, 900, 1800, 2700, 3600], id: \.self) { seconds in
                        Button { setPause(seconds) } label: {
                            Text(seconds == 0 ? "0" : "\(seconds / 60)").lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .accessibilityLabel(seconds == 0 ? String(localized: "keine Pause") : String(localized: "\(seconds / 60) Minuten Pause"))
                            .buttonStyle(.bordered)
                            .tint(entry.breakSeconds == seconds ? Theme.accent : .gray)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderless)
                Stepper(value: Binding(get: { entry.breakSeconds }, set: setPause), in: 0...(4 * 3600), step: 300) {
                    LabeledContent("Pause", value: HoursFormat.plain(entry.breakSeconds))
                }
            }
        }
    }

    private func setPause(_ seconds: Int) {
        entry.breakSeconds = seconds
        entry.details?.breaks = nil
    }

    // MARK: Details

    private var placeBinding: Binding<String> {
        Binding(get: { entry.details?.place ?? "" }, set: {
            if entry.details == nil { entry.details = EntryDetails() }
            entry.details?.place = $0
        })
    }

    private var jobBinding: Binding<String> {
        Binding(get: { entry.details?.job ?? "" }, set: {
            if entry.details == nil { entry.details = EntryDetails() }
            entry.details?.job = $0
        })
    }

    private var detailsSection: some View {
        Section("Details") {
            if documented && entry.kind != .appointment {
                TextField("Kunde und Tätigkeit, z. B. INB Muster-Markt", text: jobBinding, axis: .vertical)
                    .accessibilityIdentifier("blockJob")
                TextField("Ort, z. B. Musterstadt", text: placeBinding).accessibilityIdentifier("blockPlace")
            }
            if entry.kind == .passiveTravel {
                Toggle("Zählt als Arbeitszeit (ArbZG)", isOn: Binding(
                    get: { entry.details?.countsAsLegalWork ?? false },
                    set: {
                        if entry.details == nil { entry.details = EntryDetails() }
                        entry.details?.countsAsLegalWork = $0
                    }))
                    .accessibilityIdentifier("legalWorkToggle")
            }
            if !store.settings.categories.isEmpty && (entry.kind == .work || entry.kind == .separateTime) && !isMeal {
                CategoryPicker(entry: $entry)
            }
            TextField("Notiz", text: $entry.note, axis: .vertical)
        }
    }

    // MARK: Whole day

    private var daySection: some View {
        Section("Tag") {
            LabeledContent("Datum", value: DateText.long(date))
            if EntryDraft.allowsHalfDay(entry.kind) {
                Toggle("Halber Tag", isOn: Binding(get: { entry.dayFraction == 0.5 }, set: { entry.dayFraction = $0 ? 0.5 : nil }))
                    .accessibilityIdentifier("halfDay")
                if entry.kind == .vacation {
                    Text("Halbe Urlaubstage gelten, wenn du es mit deinem Arbeitgeber so vereinbart hast.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
            if isNew { rangeRows }
            if entry.kind == .replacementRest, let restFor = entry.details?.restFor {
                LabeledContent("Ersatz für", value: DateText.dayMonth(restFor))
            }
            TextField("Notiz", text: $entry.note, axis: .vertical)
        }
    }

    private var extraDates: [LocalDate] {
        guard isNew, rangeOn else { return [] }
        return EntryRange.dates(after: date, through: rangeEnd, settings: store.settings, existing: store.days)
    }

    @ViewBuilder private var rangeRows: some View {
        Toggle("Mehrere Tage (Zeitraum)", isOn: $rangeOn).accessibilityIdentifier("rangeToggle")
        if rangeOn {
            DatePicker("Bis", selection: LocalDate.binding($rangeEnd), in: date.adding(days: 1).date()..., displayedComponents: .date)
                .accessibilityIdentifier("rangeEnd")
            Text("\(extraDates.count) weitere Arbeitstage, Feiertage und belegte Tage ausgelassen")
                .font(.footnote).foregroundStyle(Theme.secondaryText)
        }
    }

    private var wholeDaySection: some View {
        Section {
            Toggle("Dienstreise", isOn: $isTrip).accessibilityIdentifier("tripToggle")
            if isTrip {
                if entry.kind.hasTimes && isNew { rangeRows }
                if let caption = tripCaption {
                    Label(caption, systemImage: "airplane").font(.footnote).foregroundStyle(Theme.travelText)
                        .accessibilityIdentifier("tripCaption")
                }
            }
        } header: {
            Text("Für den ganzen Tag")
        } footer: {
            Text("Die Dienstreise gilt für den Tag und fasst ihn mit den Nachbartagen zusammen. Das Ziel steht in der Notiz. Gutschrift, Soll ändern und Begründung findest du im Tag.")
        }
    }

    /// "Dienstreise · Hamburg · 2 Tage · 1 Übernachtung" for the block this day would belong to.
    private var tripCaption: String? {
        var days = store.days(in: date.firstOfMonth)
        let preview = previewDay(normalizedEntry, true)
        if let index = days.firstIndex(where: { $0.date == date }) { days[index] = preview }
        let holidays = Holidays.dates(year: date.year, region: store.settings.holidayRegion, options: store.settings.holidayOptions)
        let blocks = DayBlock.blocks(in: days, settings: store.settings.blocks, isHoliday: { holidays[$0] != nil })
        return blocks.first { $0.position(of: date) != nil }?.caption
    }

    // MARK: Effect

    private var previewKey: String {
        "\(entry.hashValue)-\(openEnd)-\(isTrip)"
    }

    private func refreshCheck() async {
        guard documented else { return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let preview = previewDay(normalizedEntry, isTrip)
        var all = store.days
        all[date] = preview.isBlank ? nil : preview
        let settings = store.settings, date = self.date
        let found = await Task.detached(priority: .userInitiated) {
            AppStore.check(date, days: all, settings: settings, now: Date())
        }.value
        guard !Task.isCancelled else { return }
        check = found
    }

    private var effectSection: some View {
        let preview = previewDay(normalizedEntry, isTrip)
        let target = store.target(preview)
        let overtime = store.overtime(preview)
        return Section {
            LabeledContent("Soll", value: HoursFormat.plain(target))
            LabeledContent("Ist", value: HoursFormat.plain(store.actualHours([preview]).actualSeconds))
            LabeledContent("Saldo des Tages") {
                Text(HoursFormat.signed(overtime)).foregroundStyle(Theme.overtimeColor(overtime)).monospacedDigit()
            }
            .accessibilityIdentifier("sheetBalance")
            if documented, entry.kind.hasTimes {
                if let violation = check.findings.first(where: { $0.severity == .violation }) {
                    Label(violation.code.shortLabel, systemImage: "exclamationmark.octagon.fill").foregroundStyle(Theme.negativeText)
                } else if let warning = check.findings.first(where: { $0.severity == .warning }) {
                    Label(warning.code.shortLabel, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warningText)
                } else {
                    Label("Prüfung ArbZG: ok", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.positiveText)
                }
            }
        } header: {
            Text("Auswirkung auf den Tag")
        } footer: {
            Text(documented ? "Gerechnet nach den Regeln des Dokumentationsmodus: halbe Tage kürzen das Soll anteilig."
                 : "Gerechnet ohne Dokumentationsmodus: ein halber Tag setzt das Soll des Tages auf 0.")
        }
    }

    // MARK: Actions

    private var entryActionsSection: some View {
        Section {
            if documented, entry.kind == .work, entry.endSeconds != nil {
                Button("Block teilen (z. B. Reise abtrennen)") {
                    onSplit()
                    dismiss()
                }
                .accessibilityIdentifier("splitBlock")
            }
            Button("Eintrag löschen", role: .destructive) {
                onDelete()
                dismiss()
            }
            .accessibilityIdentifier("deleteEntry")
        }
    }

    private func save() {
        onSave(EntrySheetResult(entry: normalizedEntry, isTrip: isTrip, extraDates: extraDates))
        dismiss()
    }
}
