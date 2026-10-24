import SwiftUI
import TokiCore

/// Planned weekly-schedule changes: each applies from its date on, earlier days keep their schedule.
struct ScheduleChangesView: View {
    @Binding var settings: Settings
    @State private var editing: Int?

    var body: some View {
        Form {
            Section {
                LabeledContent("Aktuell", value: HoursFormat.plain(settings.schedule(on: LocalDate.today()).weeklyTargetSeconds))
                ForEach(sortedIndices, id: \.self) { index in
                    Button {
                        editing = index
                    } label: {
                        LabeledContent(String(localized: "Ab \(settings.scheduleChanges[index].from.display)"),
                                       value: HoursFormat.plain(settings.scheduleChanges[index].schedule.weeklyTargetSeconds))
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in
                    let doomed = offsets.map { sortedIndices[$0] }
                    settings.scheduleChanges = settings.scheduleChanges.enumerated()
                        .filter { !doomed.contains($0.offset) }.map(\.element)
                }
                Button("Geplante Änderung hinzufügen", action: add)
                    .accessibilityIdentifier("addScheduleChange")
            } footer: {
                Text("Ab dem Datum gilt der neue Wochenplan; frühere Tage behalten ihren Plan.")
            }
        }
        .navigationTitle("Wochenplan-Änderungen")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let index = editing, settings.scheduleChanges.indices.contains(index) {
                ScheduleView(schedule: $settings.scheduleChanges[index].schedule,
                             from: $settings.scheduleChanges[index].from)
            }
        }
    }

    private var sortedIndices: [Int] {
        settings.scheduleChanges.indices.sorted { settings.scheduleChanges[$0].from < settings.scheduleChanges[$1].from }
    }

    /// Starts on the first of next month with a copy of the schedule that applies then.
    private func add() {
        let today = LocalDate.today()
        var from = LocalDate(today.year, today.month, 1).addingMonths(1)
        while settings.scheduleChanges.contains(where: { $0.from == from }) { from = from.addingMonths(1) }
        settings.scheduleChanges.append(ScheduleChange(from: from, schedule: settings.schedule(on: from)))
        editing = settings.scheduleChanges.count - 1
    }
}
