import SwiftUI
import TokiCore

/// Positioned breaks of one block, in the block's start zone. Automatic breaks stay marked until confirmed.
struct BlockBreaksSection: View {
    @Binding var entry: TimeEntry
    let date: LocalDate
    /// Problem of the breaks as they would be saved; shown in the footer.
    var problem: BreakProblem?

    var body: some View {
        let breaks = entry.details?.breaks ?? []
        Section {
            if entry.details?.breaks == nil, entry.breakSeconds > 0 {
                Stepper(value: $entry.breakSeconds, in: 0...(4 * 3600), step: 300) {
                    LabeledContent("Pause ohne Uhrzeit", value: StatementFormat.hours(entry.breakSeconds))
                }
            }
            ForEach(breaks.indices, id: \.self) { index in
                HStack {
                    DatePicker("Pause von", selection: time(index, \.startSeconds), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Text("–")
                    DatePicker("bis", selection: time(index, \.endSeconds), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Spacer()
                    if breaks[index].isAutomatic && !breaks[index].confirmed {
                        Button("Bestätigen") { change(index) { $0.confirmed = true } }
                            .buttonStyle(.bordered)
                            .font(.caption)
                            .accessibilityIdentifier("confirmBreak")
                    }
                }
                .accessibilityElement(children: .contain)
            }
            .onDelete { offsets in
                var updated = breaks
                updated.remove(atOffsets: offsets)
                entry.setBreaks(updated)
            }
            Button {
                entry.setBreaks(breaks + [Self.proposal(for: entry)])
            } label: {
                Label("Pause hinzufügen", systemImage: "plus")
            }
            .accessibilityIdentifier("blockAddBreak")
        } header: {
            Text("Pausen")
        } footer: {
            if let problem {
                Text(problem.message).foregroundStyle(Theme.negativeText)
            } else if breaks.contains(where: { $0.isAutomatic && !$0.confirmed }) {
                Text("Automatisch eingetragene Pausen zählen sofort, bleiben aber als unbestätigt markiert, bis du sie bestätigst.")
            } else if entry.details?.breaks == nil, entry.breakSeconds > 0 {
                Text("Eine Pause mit Uhrzeit ersetzt die Pause ohne Uhrzeit.")
            }
        }
    }

    /// A break in the middle of the block, on a quarter hour: 30 minutes, 15 for short blocks.
    static func proposal(for entry: TimeEntry) -> BreakInterval {
        let start = entry.startSeconds ?? 12 * 3600
        let end = max(start, entry.endSeconds ?? start + 4 * 3600)
        let length = end - start >= 3600 ? 1800 : 900
        let middle = (start + (end - start) / 2 - length / 2) / 900 * 900
        let from = max(start, middle)
        return BreakInterval(startSeconds: from, endSeconds: from + length)
    }

    private func change(_ index: Int, _ update: (inout BreakInterval) -> Void) {
        var breaks = entry.details?.breaks ?? []
        guard breaks.indices.contains(index) else { return }
        update(&breaks[index])
        entry.setBreaks(breaks)
    }

    private func time(_ index: Int, _ path: WritableKeyPath<BreakInterval, Int>) -> Binding<Date> {
        TimeOfDay.binding(Binding(
            get: { entry.details?.breaks?.indices.contains(index) == true ? entry.details!.breaks![index][keyPath: path] : 0 },
            set: { value in change(index) { $0[keyPath: path] = value } }
        ), on: date)
    }
}

/// Adds a break at a time of day (home zone) to the work block that contains it.
struct BreakEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let record: DayRecord
    let onSave: (DayRecord) -> Void
    @State private var start: Int
    @State private var end: Int

    init(record: DayRecord, preferredStart: Int?, onSave: @escaping (DayRecord) -> Void) {
        self.record = record
        self.onSave = onSave
        let first = record.entries.compactMap { TimelineBlock(entry: $0, on: record.date, home: .current) }
            .first { $0.activity != .travel && $0.end != nil }
        let proposal = first.map { BlockBreaksSection.proposal(for: $0.entry) }
        let from = preferredStart ?? proposal?.startSeconds ?? 12 * 3600
        _start = State(initialValue: from)
        _end = State(initialValue: from + 1800)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Beginn", selection: TimeOfDay.binding($start, on: record.date), displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("breakStart")
                    DatePicker("Ende", selection: TimeOfDay.binding($end, on: record.date), displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("breakEnd")
                } footer: {
                    if target == nil {
                        Text("Die Pause muss innerhalb eines Arbeitsblocks liegen.").foregroundStyle(Theme.negativeText)
                    } else if let problem = updated?.entries.first(where: { $0.id == target?.entry.id })?
                        .breakProblem(on: record.date, homeZone: store.homeZone) {
                        Text(problem.message).foregroundStyle(Theme.negativeText)
                    } else {
                        Text("Zeiten in der Zeitzone des iPhones (\(ZoneText.short(.current))).")
                    }
                }
            }
            .navigationTitle("Pause")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        save()
                        dismiss()
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("breakSave")
                }
            }
        }
    }

    private var interval: DateInterval? {
        let from = Timeline.instant(start, on: record.date, zone: .current)
        var to = Timeline.instant(end, on: record.date, zone: .current)
        if to <= from { to = Timeline.instant(end + 86400, on: record.date, zone: .current) }
        return DateInterval(start: from, end: to)
    }

    /// The work or meal block that contains the whole break.
    private var target: TimelineBlock? {
        guard let interval else { return nil }
        return record.entries.compactMap { TimelineBlock(entry: $0, on: record.date, home: store.homeZone) }.first { block in
            guard block.activity != .travel, let blockEnd = block.end else { return false }
            return block.start <= interval.start && interval.end <= blockEnd
        }
    }

    /// The day with the break added to its block.
    private var updated: DayRecord? {
        guard let target, let interval,
              let index = record.entries.firstIndex(where: { $0.id == target.entry.id }) else { return nil }
        var day = record
        let pause = BreakInterval(startSeconds: Timeline.seconds(of: interval.start, on: record.date, zone: target.startZone),
                                  endSeconds: Timeline.seconds(of: interval.end, on: record.date, zone: target.startZone))
        day.entries[index].setBreaks(((target.entry.details?.breaks ?? []) + [pause]).sorted { $0.startSeconds < $1.startSeconds })
        return day
    }

    /// Inside a block and not overlapping the block's other breaks.
    private var canSave: Bool {
        guard let target, let day = updated else { return false }
        return day.entries.first { $0.id == target.entry.id }?.breakProblem(on: record.date, homeZone: store.homeZone) == nil
    }

    private func save() {
        if canSave, let updated { onSave(updated) }
    }
}

extension BreakProblem {
    var message: String {
        switch self {
        case .outsideBlock: return String(localized: "Eine Pause liegt außerhalb des Blocks. Bitte Pause oder Blockzeiten anpassen.")
        case .overlap: return String(localized: "Zwei Pausen überschneiden sich.")
        }
    }
}
