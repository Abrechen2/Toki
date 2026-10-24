import SwiftUI
import TokiCore

/// Editor for one block of a documented day: work, business meal or passive travel, with local
/// times in their own time zones, place, positioned breaks and note.
struct BlockEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let date: LocalDate
    let isNew: Bool
    let onSave: (TimeEntry) -> Void
    @State private var entry: TimeEntry
    @State private var openEnd: Bool

    init(date: LocalDate, entry: TimeEntry, isNew: Bool, onSave: @escaping (TimeEntry) -> Void) {
        self.date = date
        self.isNew = isNew
        self.onSave = onSave
        var prepared = entry
        if prepared.details == nil { prepared.details = EntryDetails() }
        _entry = State(initialValue: prepared)
        _openEnd = State(initialValue: !isNew && entry.endSeconds == nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Art", selection: activityBinding) {
                    ForEach([Activity.work, .meal, .travel], id: \.self) { activity in
                        Text(activity.localizedName).tag(activity)
                    }
                }
                .accessibilityIdentifier("blockKind")
                timeSection
                Section {
                    TextField("Ort, z. B. Büro oder Kunde", text: placeBinding)
                        .accessibilityIdentifier("blockPlace")
                    if activity == .travel {
                        Toggle("Zählt als Arbeitszeit (ArbZG)", isOn: legalWorkBinding)
                            .accessibilityIdentifier("legalWorkToggle")
                    }
                } footer: {
                    if activity == .travel {
                        Text("Nur wenn die Reise selbst Arbeit ist, etwa selbst gefahren oder unterwegs gearbeitet. Passive Reise wird nach den Regeln des Arbeitgebers gutgeschrieben.")
                    } else if activity == .meal {
                        Text("Geschäftsessen zählen immer als Arbeitszeit nach ArbZG.")
                    }
                }
                BlockBreaksSection(entry: $entry, date: date, problem: breakProblem)
                Section("Notiz") {
                    TextField("Notiz", text: $entry.note, axis: .vertical)
                }
            }
            .navigationTitle(isNew ? "Neuer Block" : "Block")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        onSave(normalized)
                        dismiss()
                    }
                    .disabled(breakProblem != nil)
                    .accessibilityIdentifier("blockSave")
                }
            }
        }
    }

    private var timeSection: some View {
        Section("Zeit") {
            DatePicker("Beginn", selection: time(\.startSeconds), displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("blockStart")
            zoneLink("Zeitzone Beginn", zone: startZone, id: "blockStartZone") { picked in
                entry.details?.startZoneID = picked.identifier
            }
            Toggle("Ende offen (läuft noch)", isOn: $openEnd)
                .accessibilityIdentifier("blockOpenEnd")
            if !openEnd {
                DatePicker("Ende", selection: time(\.endSeconds), displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("blockEnd")
                zoneLink("Zeitzone Ende", zone: endZone, id: "blockEndZone") { picked in
                    entry.details?.endZoneID = picked.identifier
                }
                LabeledContent("Dauer", value: StatementFormat.hours(durationSeconds))
            }
        }
    }

    private func zoneLink(_ title: LocalizedStringKey, zone: TimeZone, id: String,
                          set: @escaping (TimeZone) -> Void) -> some View {
        NavigationLink {
            ZonePickerView(selected: zone.identifier) { set($0) }
        } label: {
            LabeledContent(title, value: "\(ZoneText.short(zone)) · \(zone.identifier)")
        }
        .accessibilityIdentifier(id)
    }

    // MARK: Bindings

    private var activity: Activity {
        entry.kind == .passiveTravel ? .travel : (entry.details?.isBusinessMeal == true ? .meal : .work)
    }

    private var activityBinding: Binding<Activity> {
        Binding(get: { activity }, set: { new in
            entry.kind = new == .travel ? .passiveTravel : .work
            entry.details?.isBusinessMeal = new == .meal
            if new != .travel { entry.details?.countsAsLegalWork = nil }
        })
    }

    private var placeBinding: Binding<String> {
        Binding(get: { entry.details?.place ?? "" }, set: { entry.details?.place = $0 })
    }

    private var legalWorkBinding: Binding<Bool> {
        Binding(get: { entry.details?.countsAsLegalWork ?? false }, set: { entry.details?.countsAsLegalWork = $0 })
    }

    private var startZone: TimeZone {
        entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? store.homeZone
    }

    private var endZone: TimeZone {
        entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone
    }

    private func time(_ path: WritableKeyPath<TimeEntry, Int?>) -> Binding<Date> {
        TimeOfDay.binding(Binding(get: { entry[keyPath: path] ?? 8 * 3600 }, set: { entry[keyPath: path] = $0 }), on: date)
    }

    // MARK: Result

    /// Breaks outside the block or overlapping each other would silently shorten it; saving waits for a fix.
    private var breakProblem: BreakProblem? {
        normalized.breakProblem(on: date, homeZone: store.homeZone)
    }

    private var durationSeconds: Int {
        let result = normalized
        guard let start = result.startSeconds, let end = result.endSeconds else { return 0 }
        let from = Timeline.instant(start, on: date, zone: startZone)
        let to = Timeline.instant(end, on: date, zone: endZone)
        return max(0, Int(to.timeIntervalSince(from)) - result.breakSeconds)
    }

    /// Times of day in each zone; an end that falls before the start (as instants) is on the next day.
    /// Breaks before the start move to the next day too. The end zone is kept only when it differs.
    private var normalized: TimeEntry {
        var result = entry
        let start = (entry.startSeconds ?? 8 * 3600) % 86400
        result.startSeconds = start
        if entry.details?.endZoneID == (entry.details?.startZoneID ?? TimeZone.current.identifier) {
            result.details?.endZoneID = nil
        }
        if openEnd {
            result.endSeconds = nil
        } else {
            var end = (entry.endSeconds ?? start) % 86400
            let from = Timeline.instant(start, on: date, zone: startZone)
            while Timeline.instant(end, on: date, zone: endZone) < from && end < 2 * 86400 { end += 86400 }
            result.endSeconds = end
        }
        if let breaks = entry.details?.breaks {
            let overnight = (result.endSeconds ?? 0) >= 86400
            result.setBreaks(breaks.map { item in
                var moved = item
                moved.startSeconds %= 86400
                moved.endSeconds %= 86400
                // Only a block that runs past midnight has breaks on the next day.
                if moved.startSeconds < start && overnight { moved.startSeconds += 86400 }
                if moved.endSeconds < moved.startSeconds { moved.endSeconds += 86400 }
                return moved
            }.sorted { $0.startSeconds < $1.startSeconds })
        }
        return result
    }
}

/// Searchable list of all time zones.
struct ZonePickerView: View {
    @Environment(\.dismiss) private var dismiss
    let selected: String
    let onPick: (TimeZone) -> Void
    @State private var query = ""

    var body: some View {
        List(matches, id: \.self) { identifier in
            Button {
                if let zone = TimeZone(identifier: identifier) { onPick(zone) }
                dismiss()
            } label: {
                HStack {
                    Text(identifier)
                    Spacer()
                    if let zone = TimeZone(identifier: identifier) {
                        Text(ZoneText.short(zone)).foregroundStyle(Theme.secondaryText)
                    }
                    if identifier == selected { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }
                .foregroundStyle(.primary)
            }
            .accessibilityIdentifier("zone-\(identifier)")
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Stadt oder Region")
        .navigationTitle("Zeitzone")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The home zone first, then every zone whose identifier contains the query.
    private var matches: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        let text = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        guard !text.isEmpty else { return [TimeZone.current.identifier] + all.filter { $0 != TimeZone.current.identifier } }
        return all.filter { $0.localizedCaseInsensitiveContains(text) }
    }
}
