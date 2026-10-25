import SwiftUI
import TokiCore

/// Mehr → Vorlagen (artboard 8d): the automatic presets, the own presets with their use count and
/// how many buttons an empty day shows.
struct PresetsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: PresetEditing?

    var body: some View {
        let presets = store.settings.presets
        let clock = store.settings.compliance?.isOn == true
        List {
            Section("Automatisch") {
                NavigationLink { SettingsView() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bürotag")
                        Text("aus dem Wochenplan · \(ScheduleText.times(store.settings.schedule(on: .today())))")
                            .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                    }
                }
                .accessibilityIdentifier("officePresetRow")
                Toggle(isOn: Binding(get: { presets.lastDayEnabled },
                                     set: { store.setPresetOptions(lastDayEnabled: $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wie letzter Arbeitstag")
                        Text("Zeiten, Pausen und Ort übernehmen").font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
                .accessibilityIdentifier("lastDayPreset")
            }
            Section {
                ForEach(presets.own) { preset in
                    Button { editing = PresetEditing(preset: preset, isNew: false) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name).foregroundStyle(.primary)
                                Text(PresetText.detail(preset, clock: clock))
                                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Text("\(preset.usage.count)×").font(.caption).foregroundStyle(Theme.secondaryText)
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color(white: 0.28))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ownPreset-\(preset.name)")
                }
                .onDelete { offsets in
                    for index in offsets { store.deletePreset(presets.own[index].id) }
                }
                Button {
                    editing = PresetEditing(preset: newPreset, isNew: true)
                } label: {
                    Label("Vorlage hinzufügen", systemImage: "plus")
                }
                .disabled(!presets.canAddOwn)
                .accessibilityIdentifier("addPreset")
            } header: {
                Text("Eigene")
            } footer: {
                Text("Am leeren Tag stehen die passenden Vorlagen oben, die häufigste zuerst. Aus einem fertigen Tag: „Als Vorlage sichern“ am Ende des Tages.")
            }
            Section("Anzeigen am leeren Tag") {
                Picker("Höchstens", selection: Binding(get: { presets.maxShown },
                                                       set: { store.setPresetOptions(maxShown: $0) })) {
                    ForEach(Array(PresetSettings.maxShownRange), id: \.self) { count in
                        Text(count == 1 ? String(localized: "1 Vorlage") : String(localized: "\(count) Vorlagen")).tag(count)
                    }
                }
                .pickerStyle(.navigationLink)
                .accessibilityIdentifier("maxShownPresets")
            }
        }
        .navigationTitle("Vorlagen")
        .sheet(item: $editing) { editing in
            PresetEditorView(preset: editing.preset, isNew: editing.isNew) { store.savePreset($0) }
        }
    }

    /// A new preset starts from the schedule's times of today's weekday.
    private var newPreset: WorkPreset {
        let template = store.settings.schedule(on: .today()).workEntry(for: .today())
        return WorkPreset(name: "", blocks: [PresetBlock(startSeconds: template.startSeconds ?? 8 * 3600,
                                                         endSeconds: template.endSeconds ?? 16 * 3600,
                                                         breakSeconds: template.breakSeconds)])
    }
}

struct PresetEditing: Identifiable {
    let preset: WorkPreset
    let isNew: Bool
    var id: UUID { preset.id }
}
