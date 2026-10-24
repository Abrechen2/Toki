import SwiftUI
import TokiCore

/// Marks part of a work block as passive travel: pick the block, then the travel's start and end
/// inside it, each in the block's local time. The block is split into work and travel parts.
struct TravelSplitView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let record: DayRecord
    let onSplit: (DayRecord) -> Void

    @State private var entryID: UUID?
    @State private var start = Date()
    @State private var end = Date()

    private var blocks: [Block] {
        Timeline.blocks(of: record, homeZone: store.homeZone).filter { $0.activity == .work }
    }

    private var selected: Block? { blocks.first { $0.entryID == entryID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Block", selection: $entryID) {
                        ForEach(blocks, id: \.entryID) { block in
                            Text(label(block)).tag(Optional(block.entryID))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("travelBlock")
                } header: {
                    Text("Arbeitsblock")
                }
                if let block = selected {
                    Section {
                        DatePicker("Reise ab", selection: $start, in: block.interval.start...block.interval.end,
                                   displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, zone(block, \.startZoneID))
                            .accessibilityIdentifier("travelStart")
                        DatePicker("Reise bis", selection: $end, in: block.interval.start...block.interval.end,
                                   displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, zone(block, \.endZoneID))
                            .accessibilityIdentifier("travelEnd")
                    } header: {
                        Text("Reiseabschnitt")
                    } footer: {
                        Text("Der Rest des Blocks bleibt Arbeit. Zeiten in Ortszeit des Blocks.")
                    }
                }
            }
            .navigationTitle("Reiseabschnitt markieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        if let entryID {
                            onSplit(record.splitIntoTravel(entryID: entryID, start: start, end: end, homeZone: store.homeZone))
                        }
                        dismiss()
                    }
                    .disabled(selected == nil || start >= end)
                    .accessibilityIdentifier("travelSplitSave")
                }
            }
            .onAppear { if entryID == nil { select(blocks.first) } }
            .onChange(of: entryID) { select(selected) }
        }
    }

    /// A new block starts with the whole block marked; the user narrows it down.
    private func select(_ block: Block?) {
        guard let block else { return }
        entryID = block.entryID
        start = block.interval.start
        end = block.interval.end
    }

    private func zone(_ block: Block, _ key: KeyPath<EntryDetails, String?>) -> TimeZone {
        let details = record.entries.first { $0.id == block.entryID }?.details
        let startZone = details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? store.homeZone
        return details?[keyPath: key].flatMap(TimeZone.init(identifier:)) ?? startZone
    }

    private func label(_ block: Block) -> String {
        let entry = record.entries.first { $0.id == block.entryID }
        let from = HoursFormat.clock(entry?.startSeconds ?? 0)
        let to = HoursFormat.clock(entry?.endSeconds ?? 0)
        let place = entry?.details?.place ?? ""
        return place.isEmpty ? "\(from)–\(to)" : "\(from)–\(to) · \(place)"
    }
}
