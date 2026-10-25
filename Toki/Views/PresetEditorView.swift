import SwiftUI
import TokiCore

/// Edits an own preset: name and blocks (kind, times, break, place). Passive travel is offered only
/// once the documentation mode exists; such a preset is then offered on documented days only.
struct PresetEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var preset: WorkPreset
    let isNew: Bool
    let save: (WorkPreset) -> Void

    init(preset: WorkPreset, isNew: Bool, save: @escaping (WorkPreset) -> Void) {
        _preset = State(initialValue: preset)
        self.isNew = isNew
        self.save = save
    }

    private var today: LocalDate { .today() }
    private var clock: Bool { store.settings.compliance?.isOn == true }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Montage", text: $preset.name)
                        .accessibilityIdentifier("presetName")
                }
                ForEach(preset.blocks.indices, id: \.self) { index in
                    blockSection(index)
                }
                Section {
                    Button {
                        let start = preset.blocks.last?.normalizedEnd ?? 8 * 3600
                        preset.blocks.append(PresetBlock(startSeconds: start % 86400, endSeconds: (start + 3600) % 86400))
                    } label: {
                        Label("Block", systemImage: "plus")
                    }
                    .disabled(preset.blocks.count >= WorkPreset.maxBlocks)
                    .accessibilityIdentifier("presetAddBlock")
                } footer: {
                    Text("Ohne Zeitzone gelten die Zeiten in der Heimatzeitzone. Eine Pause ohne Uhrzeit liegt im Nachweis-Modus bei der eingestellten Pausenzeit.")
                }
            }
            .navigationTitle(isNew ? String(localized: "Neue Vorlage") : preset.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        var result = preset
                        result.name = preset.name.trimmingCharacters(in: .whitespaces)
                        save(result)
                        dismiss()
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("presetSave")
                }
            }
        }
    }

    private var canSave: Bool {
        !preset.name.trimmingCharacters(in: .whitespaces).isEmpty && preset.isValid
            && preset.blocks.allSatisfy { $0.netSeconds > 0 }
    }

    private func blockSection(_ index: Int) -> some View {
        let block = binding(index)
        return Section {
            if store.settings.compliance != nil || block.wrappedValue.activity == .travel {
                Picker("Art", selection: block.activity) {
                    Text("Arbeit").tag(PresetBlock.Activity.work)
                    Text("Reise passiv").tag(PresetBlock.Activity.travel)
                    if block.wrappedValue.activity == .meal { Text("Essen").tag(PresetBlock.Activity.meal) }
                }
                .accessibilityIdentifier("presetKind-\(index)")
            }
            DatePicker("Beginn", selection: TimeOfDay.binding(block.startSeconds, on: today), displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("presetStart-\(index)")
            DatePicker("Ende", selection: TimeOfDay.binding(block.endSeconds, on: today), displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("presetEnd-\(index)")
            Picker("Pause", selection: block.breakSeconds) {
                ForEach(Set([0, 15, 30, 45, 60, 90, block.wrappedValue.breakSeconds / 60]).sorted(), id: \.self) { minutes in
                    Text(minutes == 0 ? String(localized: "keine") : Hours.plain(minutes * 60, clock: clock)).tag(minutes * 60)
                }
            }
            .accessibilityIdentifier("presetBreak-\(index)")
            TextField("Ort", text: block.place)
            if let zones = zoneText(block.wrappedValue) {
                LabeledContent("Zeitzone", value: zones)
                    .accessibilityIdentifier("presetZone-\(index)")
                Button("Heimatzeitzone verwenden") {
                    block.wrappedValue.startZoneID = nil
                    block.wrappedValue.endZoneID = nil
                }
                .accessibilityIdentifier("presetHomeZone-\(index)")
            }
            if preset.blocks.count > 1 {
                Button("Block löschen", role: .destructive) { preset.blocks.remove(at: index) }
            }
        } header: {
            Text("Block \(index + 1) · \(Hours.plain(block.wrappedValue.netSeconds, clock: clock))")
        }
    }

    /// "Asia/Dubai" or "Asia/Dubai → Europe/Berlin" for a block copied from a day abroad; nil in the
    /// home zone.
    private func zoneText(_ block: PresetBlock) -> String? {
        guard block.startZoneID != nil || block.endZoneID != nil else { return nil }
        let home = store.homeZone.identifier
        let start = block.startZoneID ?? home
        guard let end = block.endZoneID, end != start else { return start }
        return "\(start) → \(end)"
    }

    /// A block whose times or break total change drops break positions that no longer fit.
    private func binding(_ index: Int) -> Binding<PresetBlock> {
        // The index can be gone for one redraw after "Block löschen".
        Binding(get: { index < preset.blocks.count ? preset.blocks[index] : PresetBlock(startSeconds: 0, endSeconds: 0) },
                set: { new in
            guard index < preset.blocks.count else { return }
            var block = new
            let old = preset.blocks[index]
            if block.breakSeconds != old.breakSeconds { block.breaks = nil }
            if let breaks = block.breaks,
               !breaks.allSatisfy({ $0.startSeconds >= block.startSeconds && $0.endSeconds <= block.normalizedEnd }) {
                block.breaks = nil
            }
            preset.blocks[index] = block
        })
    }
}
