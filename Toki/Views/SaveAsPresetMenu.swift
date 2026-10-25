import SwiftUI
import TokiCore

/// "Als Vorlage sichern" in the day editor's menu: the finished blocks of the day (times, breaks,
/// place, category) become an own preset under a name the user gives.
struct SaveAsPresetMenu: ViewModifier {
    @Environment(AppStore.self) private var store
    /// The day as it would be saved.
    let record: DayRecord?
    @State private var naming = false
    @State private var name = ""

    func body(content: Content) -> some View {
        let preset = record.flatMap { Presets.preset(from: $0, name: "", homeZone: store.homeZone) }
        content
            .toolbar {
                if preset != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                name = ""
                                naming = true
                            } label: {
                                Label("Als Vorlage sichern", systemImage: "square.and.arrow.down.on.square")
                            }
                            .accessibilityIdentifier("saveAsPreset")
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("Tagesmenü")
                        .accessibilityIdentifier("dayMenu")
                    }
                }
            }
            .alert("Als Vorlage sichern", isPresented: $naming) {
                TextField("Name", text: $name).accessibilityIdentifier("presetNameField")
                Button("Abbrechen", role: .cancel) {}
                Button("Sichern") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    guard var preset, !trimmed.isEmpty else { return }
                    preset.name = trimmed
                    store.savePreset(preset)
                    store.showToast(String(localized: "Vorlage gesichert"))
                }
            } message: {
                Text("Zeiten, Pausen und Ort dieses Tages werden eine Vorlage für leere Tage.")
            }
    }
}
