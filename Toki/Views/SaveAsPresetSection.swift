import SwiftUI
import TokiCore

/// "Als Vorlage sichern" as the last row of the day editor: the finished blocks of the day (times,
/// breaks, place, category, zones) become an own preset under a name the user gives. A day over
/// the limits or a full preset list gets a message instead.
struct SaveAsPresetSection: View {
    @Environment(AppStore.self) private var store
    /// The day as it would be saved.
    let record: DayRecord
    @State private var naming = false
    @State private var name = ""
    @State private var message: String?

    var body: some View {
        if let preset = Presets.preset(from: record, name: "", homeZone: store.homeZone) {
            Section {
                Button {
                    if !store.settings.presets.canAddOwn {
                        message = String(localized: "Es gibt schon \(PresetSettings.maxOwn) eigene Vorlagen. Lösche zuerst eine.")
                    } else if !preset.isValid {
                        message = String(localized: "Dieser Tag passt nicht in eine Vorlage (höchstens \(WorkPreset.maxBlocks) Blöcke).")
                    } else {
                        name = ""
                        naming = true
                    }
                } label: {
                    Label("Als Vorlage sichern", systemImage: "square.and.arrow.down.on.square")
                }
                .accessibilityIdentifier("saveAsPreset")
            }
            .alert("Als Vorlage sichern", isPresented: $naming) {
                TextField("Name", text: $name).accessibilityIdentifier("presetNameField")
                Button("Abbrechen", role: .cancel) {}
                Button("Sichern") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { return }
                    var named = preset
                    named.name = trimmed
                    store.savePreset(named)
                    store.showToast(String(localized: "Vorlage gesichert"))
                }
            } message: {
                Text("Zeiten, Pausen und Ort dieses Tages werden eine Vorlage für leere Tage.")
            }
            .alert("Hinweis", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }
}
