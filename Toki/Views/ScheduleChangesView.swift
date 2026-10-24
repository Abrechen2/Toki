import SwiftUI
import TokiCore

/// Planned weekly-schedule changes: each applies from its date on, earlier days keep their schedule.
/// Changes inside a month that already has a statement are shown, not edited (ruling F5).
struct ScheduleChangesView: View {
    @Binding var settings: Settings
    @State private var editing: Int?

    var body: some View {
        Form {
            Section {
                row(String(localized: "Aktuell"), settings.schedule(on: LocalDate.today()))
                ForEach(sortedIndices, id: \.self) { index in
                    let change = settings.scheduleChanges[index]
                    let label = row(String(localized: "Ab \(change.from.display)"), change.schedule)
                    if settings.isScheduleChangeLocked(at: index) {
                        label.foregroundStyle(Theme.secondaryText)
                            .deleteDisabled(true)
                    } else {
                        Button { editing = index } label: { label }
                            .foregroundStyle(.primary)
                    }
                }
                .onDelete { offsets in
                    settings.removeScheduleChanges(at: offsets.map { sortedIndices[$0] })
                }
                Button("Geplante Änderung hinzufügen", action: add)
                    .accessibilityIdentifier("addScheduleChange")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ab dem Datum gilt der neue Wochenplan; frühere Tage behalten ihren Plan.")
                    if let locked = settings.lockedThrough {
                        Text("Bis \(locked.display) gibt es Monatsnachweise: Daten bis dahin sind gesperrt.")
                    }
                }
            }
        }
        .navigationTitle("Wochenplan-Änderungen")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let index = editing, settings.scheduleChanges.indices.contains(index) {
                ScheduleView(schedule: $settings.scheduleChanges[index].schedule, from: fromBinding(index),
                             earliest: settings.firstUnlockedDate, clock: settings.compliance?.isOn == true)
            }
        }
    }

    /// Title with the weekday breakdown below ("Mo–Do 8:30 · Fr 5:00") and the week total on the right.
    private func row(_ title: String, _ schedule: WeekSchedule) -> some View {
        LabeledContent {
            Text(ScheduleText.weekly(schedule)).monospacedDigit()
        } label: {
            Text(title)
            Text(ScheduleText.breakdown(schedule))
        }
    }

    private var sortedIndices: [Int] {
        settings.scheduleChanges.indices.sorted { settings.scheduleChanges[$0].from < settings.scheduleChanges[$1].from }
    }

    /// A date another change already uses, or one inside the locked period, is not taken.
    private func fromBinding(_ index: Int) -> Binding<LocalDate> {
        Binding(get: { settings.scheduleChanges.indices.contains(index) ? settings.scheduleChanges[index].from : .today() },
                set: { settings.setScheduleChangeDate(at: index, to: $0) })
    }

    /// Starts on the first of next month (after any locked month) with a copy of the schedule that applies then.
    private func add() {
        editing = settings.addScheduleChange(today: LocalDate.today())
    }
}
