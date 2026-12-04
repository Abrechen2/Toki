import SwiftUI
import TokiCore

/// "Eigene freie Tage": cantonal holidays, company holidays, bridge days. They count like public holidays.
struct CustomFreeDaysView: View {
    @Binding var days: [CustomFreeDay]
    @State private var editing: CustomFreeDay?

    var body: some View {
        List {
            Section {
                if days.isEmpty {
                    Text("Noch keine eigenen freien Tage").foregroundStyle(Theme.secondaryText)
                }
                ForEach(days.sorted { $0.date < $1.date }) { day in
                    Button { editing = day } label: {
                        LabeledContent {
                            Text(day.yearly ? String(localized: "jedes Jahr") : String(day.date.year))
                                .foregroundStyle(Theme.secondaryText)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(day.name.isEmpty ? String(localized: "Freier Tag") : day.name)
                                Text(DateText.medium(day.date)).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions { Button("Löschen", role: .destructive) { days.removeAll { $0.id == day.id } } }
                }
                Button {
                    editing = CustomFreeDay(date: .today(), name: "")
                } label: {
                    Label("Freien Tag hinzufügen", systemImage: "plus")
                }
                .accessibilityIdentifier("addFreeDay")
            } footer: {
                Text("Sie zählen wie Feiertage: kein Soll an diesem Tag. Für Feiertage deines Kantons, Betriebsferien oder Brückentage. Österreich und die Schweiz haben ihre eigenen Feiertage, bei der Schweiz sind nur der 1. August bundesweit, den Rest trägst du hier ein.")
            }
        }
        .navigationTitle("Eigene freie Tage")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { day in
            FreeDayEditor(day: day) { saved in
                if let index = days.firstIndex(where: { $0.id == saved.id }) { days[index] = saved } else { days.append(saved) }
            }
        }
    }
}

private struct FreeDayEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var day: CustomFreeDay
    let save: (CustomFreeDay) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Berchtoldstag", text: $day.name).accessibilityIdentifier("freeDayName")
                    DatePicker("Datum", selection: LocalDate.binding($day.date), displayedComponents: .date)
                    Toggle("Jedes Jahr", isOn: $day.yearly)
                } footer: {
                    Text("Jedes Jahr gilt ab dem Jahr des Datums, frühere Jahre bleiben unverändert.")
                }
            }
            .navigationTitle("Freier Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        day.name = day.name.trimmingCharacters(in: .whitespaces)
                        save(day)
                        dismiss()
                    }
                    .accessibilityIdentifier("saveFreeDay")
                }
            }
        }
    }
}
