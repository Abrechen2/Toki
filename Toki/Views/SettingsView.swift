import SwiftUI
import TokiCore

/// "Job bearbeiten" like myTime: name, default values, overtime and vacation settings.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Settings?
    /// The settings when the screen opened; edits are saved as they happen, so this is what the
    /// account looked like before them.
    @State private var opened: Settings?

    /// Hours as clock values ("39:00") while the documentation mode is on, like its other screens.
    private var clock: Bool { draft?.compliance?.isOn == true }

    var body: some View {
        Form {
            if draft != nil {
                Section("Name") {
                    TextField("Name", text: binding(\.jobName))
                }
                Section("Standardwerte") {
                    NavigationLink {
                        ScheduleView(schedule: binding(\.schedule), clock: clock)
                    } label: {
                        LabeledContent("Standardwerte für neue Einträge",
                                       value: Hours.plain(binding(\.schedule).wrappedValue.weeklyTargetSeconds, clock: clock))
                    }
                    .accessibilityIdentifier("defaultValues")
                    Picker("Land und Bundesland (Feiertage)", selection: binding(\.holidayRegion)) {
                        ForEach(HolidayRegion.allCases, id: \.self) { Text($0.germanName).tag($0) }
                    }
                    NavigationLink {
                        CustomFreeDaysView(days: Binding(get: { (draft ?? store.settings).holidayOptions.extraDays },
                                                         set: { draft?.holidayOptions.extraDays = $0 }))
                    } label: {
                        LabeledContent("Eigene freie Tage", value: String((draft ?? store.settings).holidayOptions.extraDays.count))
                    }
                    .accessibilityIdentifier("freeDays")
                }
                yearEndSection
                ComplianceSettingsSections(settings: settingsBinding, saved: opened ?? store.settings, days: store.sortedDays)
                Section {
                    LabeledContent("Anfängliche Überstunden") {
                        TextField("0", value: hoursBinding, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110) // leaves the German label room
                    }
                } header: {
                    Text("Überstunden")
                } footer: {
                    Text("In Stunden, Stand vor dem ersten erfassten Tag.")
                }
                Section {
                    LabeledContent("Urlaubstage pro Jahr") {
                        TextField("30", value: bounded(\.entitlementPerYear, 0...366), format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110) // leaves the German label room
                    }
                    LabeledContent("Anfängliche Urlaubstage") {
                        TextField("0", value: bounded(\.anchor.value, -10_000...10_000), format: .number)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110) // leaves the German label room
                    }
                    DatePicker("Stand am Ende von", selection: LocalDate.binding(binding(\.anchor.date)),
                               displayedComponents: .date)
                    TextField("Notiz zum Startwert", text: binding(\.anchor.note))
                } header: {
                    Text("Urlaub")
                } footer: {
                    Text("Resturlaub = anfängliche Urlaubstage + Anspruch an jedem 1. Januar danach − Urlaubstage + Gutschriften. Nichts verfällt.")
                }
            }
        }
        .navigationTitle("Job bearbeiten")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Sichern") {
                    if let draft { store.saveSettings(draft) }
                    store.showToast(String(localized: "Gespeichert"))
                    dismiss()
                }
                .accessibilityIdentifier("saveSettings")
            }
        }
        .onAppear {
            if draft == nil {
                draft = store.settings
                opened = store.settings
            }
        }
        // Leaving with the back button must not lose changes, e.g. new default values.
        .onChange(of: draft) { _, new in
            if let new, new != store.settings { store.saveSettings(new) }
        }
    }

    /// 24 and 31 December: what the employer agreed; off (ordinary workdays) unless set.
    private var yearEndSection: some View {
        let rule = Binding<YearEndRule>(
            get: { draft?.yearEndDays?.rule ?? .workday },
            set: { new in
                if new == .workday { draft?.yearEndDays = nil }
                else { draft?.yearEndDays = YearEndDays(rule: new, from: draft?.yearEndDays?.from ?? .today()) }
            })
        return Section {
            Picker("24. und 31. Dezember", selection: rule) {
                Text("Normale Arbeitstage").tag(YearEndRule.workday)
                Text("Halber Tag frei").tag(YearEndRule.halfDayOff)
                Text("Urlaub kostet halb").tag(YearEndRule.halfVacationCost)
            }
            .accessibilityIdentifier("yearEndRule")
            if let from = draft?.yearEndDays?.from {
                DatePicker("Gilt ab", selection: LocalDate.binding(Binding(get: { from }, set: { draft?.yearEndDays?.from = $0 })),
                           displayedComponents: .date)
                    .accessibilityIdentifier("yearEndFrom")
            }
        } header: {
            Text("Jahresende")
        } footer: {
            Text("Beide Tage sind keine Feiertage. Wie dein Arbeitgeber sie behandelt, steht im Vertrag, Tarifvertrag oder in einer Betriebsvereinbarung. „Halber Tag frei“ halbiert das Soll und ein genommener Urlaubstag kostet einen halben. „Urlaub kostet halb“ lässt das Soll und zieht für einen Urlaubstag nur einen halben ab. Es gilt nur an Arbeitstagen und ab dem Datum, frühere Jahre bleiben unverändert.")
        }
    }

    private var settingsBinding: Binding<Settings> {
        Binding(get: { draft ?? store.settings }, set: { draft = $0 })
    }

    private func binding<Value>(_ path: WritableKeyPath<Settings, Value>) -> Binding<Value> {
        Binding(get: { (draft ?? store.settings)[keyPath: path] }, set: { draft?[keyPath: path] = $0 })
    }

    /// Accepts only finite values inside the range; anything else keeps the previous value.
    private func bounded(_ path: WritableKeyPath<Settings, Double>, _ range: ClosedRange<Double>) -> Binding<Double> {
        Binding(get: { (draft ?? store.settings)[keyPath: path] },
                set: { value in if value.isFinite && range.contains(value) { draft?[keyPath: path] = value } })
    }

    private var hoursBinding: Binding<Double> {
        Binding(get: { Double((draft ?? store.settings).initialOvertimeSeconds) / 3600 },
                set: { hours in
                    // Ignore impossible input instead of trapping in Int(Double).
                    if let seconds = Safe.seconds(hours: hours, limitHours: 100_000, allowNegative: true) {
                        draft?.initialOvertimeSeconds = seconds
                    }
                })
    }
}

/// "Standardwerte für neue Einträge": per weekday the default times and, independently, the target.
/// Applies to every day without entries; days with entries keep their target.
struct ScheduleView: View {
    @Binding var schedule: WeekSchedule
    /// Set when editing a planned change: the day the schedule starts to apply.
    var from: Binding<LocalDate>?
    /// Earliest date `from` may take (after months with a statement); nil = any.
    var earliest: LocalDate?
    /// Hours as clock values ("8:15") while the documentation mode is on.
    var clock = false

    /// Monday first, Apple weekday numbers.
    private let order = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        Form {
            if let from {
                Section {
                    Group {
                        if let earliest {
                            DatePicker("Gilt ab", selection: LocalDate.binding(from), in: earliest.date()...,
                                       displayedComponents: .date)
                        } else {
                            DatePicker("Gilt ab", selection: LocalDate.binding(from), displayedComponents: .date)
                        }
                    }
                    .accessibilityIdentifier("scheduleChangeFrom")
                }
            }
            Section {
                LabeledContent("Soll pro Woche", value: Hours.plain(schedule.weeklyTargetSeconds, clock: clock))
                    .accessibilityIdentifier("weeklyTarget")
            } footer: {
                Text("Summe der Sollstunden aller Arbeitstage.")
            }
            ForEach(order, id: \.self) { weekday in
                Section(Calendar.current.weekdaySymbols[weekday - 1]) {
                    Toggle("Arbeitstag", isOn: workdayBinding(weekday))
                    if let template = schedule.days[weekday] {
                        Stepper(value: field(weekday, \.targetSeconds), in: 0...(16 * 3600), step: 900) {
                            LabeledContent("Sollstunden", value: Hours.plain(template.targetSeconds, clock: clock))
                        }
                        .accessibilityIdentifier("target-\(weekday)")
                        DatePicker("Beginn", selection: TimeOfDay.binding(field(weekday, \.startSeconds), on: .today()),
                                   displayedComponents: .hourAndMinute)
                        DatePicker("Ende", selection: TimeOfDay.binding(field(weekday, \.endSeconds), on: .today()),
                                   displayedComponents: .hourAndMinute)
                        Stepper(value: field(weekday, \.breakSeconds), in: 0...(4 * 3600), step: 300) {
                            LabeledContent("Pause", value: Hours.plain(template.breakSeconds, clock: clock))
                        }
                        let fromTimes = TimeEntry.work(start: template.startSeconds, end: template.endSeconds,
                                                       breakSeconds: template.breakSeconds).workedSeconds
                        if fromTimes != template.targetSeconds {
                            Text("Zeiten ergeben \(Hours.plain(fromTimes, clock: clock))")
                                .font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Sollstunden und Standardzeiten gelten für alle Tage ohne Eintrag; Tage mit Einträgen behalten ihr Soll.")
            }
        }
        .navigationTitle("Standardwerte")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Switching a day on copies the first existing workday template (or 08:30–16:30, 8 h).
    private func workdayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding(get: { schedule.days[weekday] != nil }, set: { on in
            guard on else {
                schedule.days[weekday] = nil
                return
            }
            let entry = schedule.workEntry(for: LocalDate(2026, 1, 5)) // a Monday
            let start = entry.startSeconds ?? 30600, end = entry.endSeconds ?? 59400
            schedule.days[weekday] = DayTemplate(targetSeconds: max(0, end - start - entry.breakSeconds),
                                                 startSeconds: start, endSeconds: end, breakSeconds: entry.breakSeconds)
        })
    }

    private func field(_ weekday: Int, _ path: WritableKeyPath<DayTemplate, Int>) -> Binding<Int> {
        Binding(get: { schedule.days[weekday]?[keyPath: path] ?? 0 },
                set: { schedule.days[weekday]?[keyPath: path] = $0 })
    }
}
