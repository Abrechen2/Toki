import SwiftUI
import TokiCore

/// "Automatik": everything Toki enters by itself - the office place, the place in the entry, the
/// automatic break and the stamping by location. One screen instead of three places.
struct AutomaticSettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Form {
            Section {
                NavigationLink { OfficeSettingsView() } label: {
                    LabeledContent("Automatisch per Ort") {
                        Text(officeSummary).foregroundStyle(store.settings.office == nil ? Theme.secondaryText : Theme.positiveText)
                    }
                }
                .accessibilityIdentifier("officeSettings")
            } header: {
                Text("Ort")
            } footer: {
                Text("Toki trägt Beginn und Ende aus deinen Aufenthalten ein. Tage, die du von Hand einträgst, bleiben unangetastet.")
            }
            if isDocumented {
                Section {
                    OptionalSecondsRow(title: "Pause automatisch eintragen",
                                       detail: String(localized: "gesetzliche Mindestpause, Beginn änderbar"),
                                       value: field(\.autoBreakStartSeconds), initial: 12 * 3600, range: 0...(24 * 3600),
                                       toggleID: "autoBreak", valueID: "autoBreakValue", asTime: true)
                    Picker("Stempeln per Standort", selection: field(\.locationSpan)) {
                        Text("erster bis letzter Aufenthalt").tag(LocationSpan.firstToLast)
                        Text("jeder Aufenthalt ein Block").tag(LocationSpan.eachStay)
                    }
                    .accessibilityIdentifier("locationSpan")
                } header: {
                    Text("Pause und Stempeln")
                } footer: {
                    Text("Gilt ab heute, frühere Tage behalten ihre Regeln.")
                }
            }
        }
        .navigationTitle("Automatik")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isDocumented: Bool { store.settings.compliance?.isOn == true }

    private var officeSummary: String {
        store.settings.office.map { String(localized: "An · \($0.name)") } ?? String(localized: "Aus")
    }

    /// Reads and writes the store's settings directly: the office screen below saves on its own, so a copy
    /// taken here would overwrite its change later.
    private var rules: Binding<ComplianceRules> {
        Binding(get: { store.settings.compliance?.currentRules ?? ComplianceRules() },
                set: { rules in
                    var next = store.settings
                    next.compliance?.updateRules(rules, today: LocalDate.today())
                    if next != store.settings { store.saveSettings(next) }
                })
    }

    private func field<Value>(_ path: WritableKeyPath<ComplianceRules, Value>) -> Binding<Value> {
        Binding(get: { rules.wrappedValue[keyPath: path] },
                set: { value in
                    var next = rules.wrappedValue
                    next[keyPath: path] = value
                    rules.wrappedValue = next
                })
    }
}
