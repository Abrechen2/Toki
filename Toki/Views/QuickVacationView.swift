import SwiftUI
import TokiCore

/// Quick vacation entry: first day + end date or number of workdays. Workdays of the schedule are
/// booked as vacation; weekends, public holidays and days with entries are skipped. Every day can
/// be unticked in the preview before anything is saved.
struct QuickVacationView: View {
    enum Mode: Hashable { case until, count }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var start: LocalDate
    @State private var end: LocalDate
    @State private var mode: Mode = .until
    /// Number of vacation days in "Anzahl Tage": in half-day steps, a half day is the last booked day.
    @State private var amount = 5.0
    @State private var note = ""
    @State private var excluded: Set<LocalDate> = []
    @State private var firstHalf = false
    @State private var lastHalf = false

    init(start: LocalDate) {
        _start = State(initialValue: start)
        _end = State(initialValue: start.adding(days: 4))
    }

    private var plan: [PlannedDay] {
        // Planned schedule changes and the holiday options apply per date.
        switch mode {
        case .until:
            return VacationPlanner.plan(from: start, to: end, settings: store.settings, existing: store.days)
        case .count:
            return VacationPlanner.plan(from: start, workdays: Int(amount.rounded(.up)), settings: store.settings,
                                        existing: store.days)
        }
    }

    /// The last day is half: by the switch (until a date) or by a fractional amount (number of days).
    private var endsHalf: Bool { mode == .until ? lastHalf : amount.truncatingRemainder(dividingBy: 1) != 0 }

    /// Vacation days the booking takes off the account: half for a half first or last day, and the
    /// year-end rule's half for 24 and 31 December.
    private func cost(of dates: [LocalDate]) -> Double {
        dates.enumerated().reduce(0.0) { total, item in
            let isHalf = (item.offset == 0 && firstHalf) || (item.offset == dates.count - 1 && endsHalf)
            return total + (isHalf ? 0.5 : 1) * store.settings.vacationFactor(on: item.element)
        }
    }

    private var datesToBook: [LocalDate] {
        plan.filter { $0.status == .book && !excluded.contains($0.date) }.map(\.date)
    }

    var body: some View {
        let plan = plan
        let dates = datesToBook
        NavigationStack {
            Form {
                Section {
                    DatePicker("Erster Tag", selection: LocalDate.binding($start), displayedComponents: .date)
                    Picker("Dauer", selection: $mode) {
                        Text("Bis Datum").tag(Mode.until)
                        Text("Anzahl Tage").tag(Mode.count)
                    }
                    .pickerStyle(.segmented)
                    switch mode {
                    case .until:
                        DatePicker("Letzter Tag", selection: LocalDate.binding($end), in: start.date()...,
                                   displayedComponents: .date)
                    case .count:
                        Stepper(value: $amount, in: 0.5...60, step: 0.5) {
                            LabeledContent("Urlaubstage", value: HoursFormat.days(amount))
                        }
                        .accessibilityIdentifier("vacationAmount")
                    }
                    if dates.count == 1 {
                        Toggle("Nur halber Tag", isOn: $firstHalf).accessibilityIdentifier("firstDayHalf")
                    } else {
                        Toggle("Erster Tag nur halb", isOn: $firstHalf).accessibilityIdentifier("firstDayHalf")
                        if mode == .until {
                            Toggle("Letzter Tag nur halb", isOn: $lastHalf).accessibilityIdentifier("lastDayHalf")
                        }
                    }
                    TextField("Notiz, z. B. Reiseziel", text: $note)
                }

                Section {
                    ForEach(plan) { day in
                        PlannedDayRow(day: day, isOn: Binding(
                            get: { !excluded.contains(day.date) },
                            set: { on in if on { excluded.remove(day.date) } else { excluded.insert(day.date) } }
                        ))
                    }
                } header: {
                    Text("Vorschau")
                } footer: {
                    if let last = dates.last {
                        Text("Resturlaub nach dem \(last.display): \(HoursFormat.days(store.vacationBalance(on: last) - cost(of: dates))) Tage")
                    }
                }
            }
            .navigationTitle("Urlaub eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: start) { _, newStart in
                if end < newStart { end = newStart }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "\(HoursFormat.days(cost(of: dates))) Tage eintragen")) {
                        store.bookVacation(dates, note: note.trimmingCharacters(in: .whitespaces),
                                           halfFirst: firstHalf, halfLast: endsHalf)
                        store.showToast(String(localized: "\(HoursFormat.days(cost(of: dates))) Urlaubstage eingetragen"))
                        dismiss()
                    }
                    .disabled(dates.isEmpty)
                    .accessibilityIdentifier("bookVacation")
                }
            }
        }
    }
}

private struct PlannedDayRow: View {
    let day: PlannedDay
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(DateText.weekdayShort(day.date))
                .font(.caption.bold())
                .foregroundStyle(day.date.isWeekend ? Theme.weekend : Theme.secondaryText)
                .frame(width: 32, alignment: .leading)
            Text(day.date.display).font(.subheadline.monospacedDigit())
            Spacer()
            switch day.status {
            case .book:
                Toggle("Urlaub", isOn: $isOn).labelsHidden()
            case .weekend:
                Text("frei").font(.caption).foregroundStyle(Theme.secondaryText)
            case .holiday(let name):
                Text(name).font(.caption).foregroundStyle(Theme.weekend)
            case .hasEntries:
                Text("hat Einträge").font(.caption).foregroundStyle(Theme.negativeText)
            }
        }
    }
}
