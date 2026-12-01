import SwiftUI
import TokiCore

/// "Weitere Jobs": a side job has its own colour and usual place. Its entries run separately from the
/// main job's account and are exported on their own (Export > Inhalt).
struct JobsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: EntryCategory?
    @State private var deleting: EntryCategory?

    private var jobs: [EntryCategory] { store.settings.categories.filter(\.isJob) }

    var body: some View {
        List {
            Section {
                if jobs.isEmpty {
                    Text("Noch kein weiterer Job").foregroundStyle(Theme.secondaryText)
                }
                ForEach(jobs) { job in
                    Button { editing = job } label: {
                        HStack {
                            CategoryBadge(category: job)
                            Spacer()
                            if let place = job.defaultPlace, !place.isEmpty {
                                Text(place).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions { Button("Löschen", role: .destructive) { deleting = job } }
                }
                Button {
                    editing = EntryCategory(name: "", colorIndex: store.settings.categories.count, countsAsWorkTime: false,
                                            isJob: true)
                } label: {
                    Label("Job hinzufügen", systemImage: "plus")
                }
                .accessibilityIdentifier("addJob")
            } footer: {
                Text("Die Zeiten eines weiteren Jobs zählen nicht für Soll und Überstunden des Hauptjobs. Beim Eintragen wählst du den Job im Eintrag unter „Kategorie“, der Ort kommt von allein.")
            }
        }
        .navigationTitle("Weitere Jobs")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { job in
            JobEditor(job: job, isNew: store.category(job.id) == nil)
        }
        .alert("Job löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) {
                if let deleting { store.deleteCategory(deleting.id) }
            }
        } message: {
            Text("Die \(deleting.map { store.entryCount(in: $0.id) } ?? 0) Einträge behalten ihre Zeiten und bleiben, wie sie gerechnet werden; nur der Job fällt weg.")
        }
    }
}

private struct JobEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var job: EntryCategory
    let isNew: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Kurierdienst", text: $job.name)
                        .accessibilityIdentifier("jobName")
                    HStack(spacing: 10) {
                        ForEach(Theme.categoryColors.indices, id: \.self) { index in
                            Button { job.colorIndex = index } label: {
                                Circle()
                                    .fill(Theme.categoryColors[index])
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().stroke(.white, lineWidth: job.colorIndex == index ? 3 : 0))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Farbe \(index + 1)")
                        }
                    }
                }
                Section {
                    TextField("Ort, z. B. Lager Nord", text: Binding(get: { job.defaultPlace ?? "" },
                                                                    set: { job.defaultPlace = $0 }))
                        .accessibilityIdentifier("jobPlace")
                } footer: {
                    Text("Wird in neue Einträge dieses Jobs eingetragen, wenn dort noch kein Ort steht.")
                }
            }
            .navigationTitle(isNew ? "Neuer Job" : "Job")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        job.name = job.name.trimmingCharacters(in: .whitespaces)
                        job.countsAsWorkTime = false
                        store.saveCategory(job)
                        store.showToast(String(localized: "Gespeichert"))
                        dismiss()
                    }
                    .disabled(job.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("saveJob")
                }
            }
        }
    }
}
