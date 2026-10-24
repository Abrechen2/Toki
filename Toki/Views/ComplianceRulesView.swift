import SwiftUI
import TokiCore

/// "Regeln": the employer-specific rules of the documentation mode. Every change applies from today
/// on (a new policy version); earlier days keep the rules that covered them.
struct ComplianceRulesView: View {
    @Binding var settings: Settings
    /// The text field of the close section a tap anywhere on its row focuses.
    @FocusState private var focused: CloseField?

    private enum CloseField: Hashable { case employee, employer, recipient }

    var body: some View {
        Form {
            accountSection
            checkSection
            Section {
                // Title above, the limits below at full width: left-aligned, no ragged right edge.
                VStack(alignment: .leading, spacing: 4) {
                    Text("Gesetzliche Grenzen")
                    // Two fixed lines that shrink rather than wrap (German hyphenation broke words).
                    Group {
                        Text("10 h · Pausen 30/45 min · 11 h Ruhe · 15 freie Sonntage")
                        Text("Ersatzruhetag binnen 2 bzw. 8 Wochen inkl. Einsatztag")
                    }
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("statutoryLimits")
            } footer: {
                Text("Fest, nicht einstellbar.")
            }
            closeSection
            Section {
                EmptyView()
            } footer: {
                Text("Vorgaben beim ersten Einschalten: Reisezeit 1:1, keine Mindestgutschrift, kein Zuschlag, keine Grenzen, Pause nicht automatisch. Automatische Pausen und Lücken bestätigst du mit einem Tipp. Änderungen gelten ab heute.")
            }
        }
        .navigationTitle("Regeln")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Sections

    private var accountSection: some View {
        Section("Zeitkonto") {
            Picker("Passive Reisezeit", selection: travelKind) {
                Text("1:1").tag(TravelKind.full)
                Text("höchstens … h/Tag").tag(TravelKind.capped)
                Text("50 %").tag(TravelKind.half)
                Text("gar nicht").tag(TravelKind.none)
            }
            .accessibilityIdentifier("travelCredit")
            if case .cappedPerDay(let cap) = rules.wrappedValue.travelCredit {
                Stepper(value: travelCap, in: 0...(24 * 3600), step: 900) {
                    LabeledContent("Höchstens pro Tag", value: ComplianceRulesView.clock(cap))
                }
                .accessibilityIdentifier("travelCapValue")
            }
            Toggle(isOn: field(\.businessMealsCount)) {
                Text("Geschäftsessen fürs Konto")
                Text("dienstlich veranlasst").font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .accessibilityIdentifier("businessMeals")
            OptionalSecondsRow(title: "Mindestgutschrift", detail: String(localized: "je Einsatz am Wochenende/Feiertag"),
                               value: field(\.weekendMinimumSeconds), initial: 8 * 3600, range: 0...(24 * 3600),
                               toggleID: "weekendMinimum", valueID: "weekendMinimumValue")
            Picker("Zuschlag Sonntag/Feiertag", selection: field(\.holidaySurchargePercent)) {
                ForEach(surchargeOptions, id: \.self) { percent in
                    if percent == 0 { Text("keiner").tag(percent) } else { Text(verbatim: "\(percent) %").tag(percent) }
                }
            }
            .accessibilityIdentifier("holidaySurcharge")
            Toggle(isOn: field(\.restDayDebitsTarget)) {
                Text("Ersatzruhetag")
                Text("belastet das Konto mit dem Tagessoll").font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .accessibilityIdentifier("restDayDebitsTarget")
            OptionalSecondsRow(title: "Obergrenze", detail: String(localized: "Hinweis: Abbau vereinbaren"),
                               value: field(\.upperLimitSeconds), initial: 120 * 3600, range: 0...(2000 * 3600),
                               toggleID: "upperLimit", valueID: "upperLimitValue", step: 3600, hours: true)
            OptionalSecondsRow(title: "Untergrenze", detail: String(localized: "Minusstunden erlaubt bis"),
                               value: lowerLimit, initial: 20 * 3600, range: 0...(2000 * 3600),
                               toggleID: "lowerLimit", valueID: "lowerLimitValue", step: 3600, hours: true, minus: true)
        }
    }

    private var checkSection: some View {
        Section("Prüfung") {
            Picker("Nach Reisezeit fragen", selection: field(\.askForTravel)) {
                Text("immer").tag(TravelPrompt.always)
                Text("nur wenn nötig").tag(TravelPrompt.whenNeeded)
                Text("nie").tag(TravelPrompt.never)
            }
            .accessibilityIdentifier("askForTravel")
            OptionalSecondsRow(title: "Pause automatisch eintragen", detail: String(localized: "gesetzliche Mindestpause, Beginn änderbar"),
                               value: field(\.autoBreakStartSeconds), initial: 12 * 3600, range: 0...(24 * 3600),
                               toggleID: "autoBreak", valueID: "autoBreakValue", asTime: true)
            Picker("Stempeln per Standort", selection: field(\.locationSpan)) {
                Text("erster bis letzter Aufenthalt").tag(LocationSpan.firstToLast)
                Text("jeder Aufenthalt ein Block").tag(LocationSpan.eachStay)
            }
            .accessibilityIdentifier("locationSpan")
            Picker(selection: field(\.lateEntryAfterDays)) {
                Text("ab Folgetag").tag(1)
                Text("ab 2 Tagen").tag(2)
                Text("ab 7 Tagen").tag(7)
                Text("nie").tag(0)
            } label: {
                Text("Als nachgetragen markieren")
                Text("wenn erst später erfasst").font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .accessibilityIdentifier("lateEntryAfterDays")
            Toggle(isOn: $settings.holidayOptions.assumptionDay) {
                Text("Mariä Himmelfahrt")
                Text("Feiertag am Arbeitsort (Bayern)").font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .accessibilityIdentifier("holidayAssumption")
            Stepper(value: field(\.visitRetentionDays), in: LocationDay.minimumRetentionDays...365) {
                LabeledContent("Aufenthalte speichern für", value: String(localized: "\(rules.wrappedValue.visitRetentionDays) Tage"))
            }
            .accessibilityIdentifier("visitRetentionDays")
        }
    }

    private var closeSection: some View {
        Section("Monatsabschluss") {
            // A short label keeps each field on the label's line; a tap anywhere on the row focuses it.
            LabeledContent("Name") {
                TextField("Vor- und Nachname", text: field(\.employeeName))
                    .multilineTextAlignment(.trailing)
                    .textContentType(.name)
                    .focused($focused, equals: .employee)
                    .accessibilityIdentifier("employeeName")
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = .employee }
            LabeledContent("Arbeitgeber") {
                TextField("optional", text: field(\.employerName))
                    .multilineTextAlignment(.trailing)
                    .focused($focused, equals: .employer)
                    .accessibilityIdentifier("employerName")
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = .employer }
            Stepper(value: field(\.reminderDay), in: 1...28) {
                Text("Erinnerung")
                Text("bis zum \(rules.wrappedValue.reminderDay). des Folgemonats")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .accessibilityIdentifier("reminderDay")
            LabeledContent("Empfänger") {
                TextField("Name, E-Mail", text: field(\.recipient))
                    .multilineTextAlignment(.trailing).textInputAutocapitalization(.never)
                    .focused($focused, equals: .recipient)
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = .recipient }
            Toggle("Unterschriftsfelder im PDF", isOn: field(\.signatureFields))
            Toggle(isOn: field(\.archiveStatements)) {
                Text("Abschlüsse aufbewahren")
                Text("jedes PDF dauerhaft im Sicherungsordner").font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    // MARK: Bindings

    /// Reads the current rules; writes start a new policy version from today (or edit today's).
    private var rules: Binding<ComplianceRules> {
        Binding(get: { settings.compliance?.currentRules ?? ComplianceRules() },
                set: { settings.compliance?.updateRules($0, today: LocalDate.today()) })
    }

    private func field<Value>(_ path: WritableKeyPath<ComplianceRules, Value>) -> Binding<Value> {
        Binding(get: { rules.wrappedValue[keyPath: path] },
                set: { value in
                    var next = rules.wrappedValue
                    next[keyPath: path] = value
                    rules.wrappedValue = next
                })
    }

    /// The lower limit is stored negative; the page edits the magnitude.
    private var lowerLimit: Binding<Int?> {
        Binding(get: { rules.wrappedValue.lowerLimitSeconds.map { -$0 } },
                set: { value in
                    var next = rules.wrappedValue
                    next.lowerLimitSeconds = value.map { -$0 }
                    rules.wrappedValue = next
                })
    }

    private var surchargeOptions: [Int] {
        let current = rules.wrappedValue.holidaySurchargePercent
        return [0, 25, 50].contains(current) ? [0, 25, 50] : [0, 25, 50, current].sorted()
    }

    private enum TravelKind: Hashable { case full, capped, half, none }

    private var travelKind: Binding<TravelKind> {
        Binding(get: {
            switch rules.wrappedValue.travelCredit {
            case .full: .full
            case .cappedPerDay: .capped
            case .percent: .half
            case .none: .none
            }
        }, set: { kind in
            var next = rules.wrappedValue
            switch kind {
            case .full: next.travelCredit = .full
            case .capped: next.travelCredit = .cappedPerDay(seconds: 2 * 3600)
            case .half: next.travelCredit = .percent(50)
            case .none: next.travelCredit = .none
            }
            rules.wrappedValue = next
        })
    }

    private var travelCap: Binding<Int> {
        Binding(get: {
            if case .cappedPerDay(let cap) = rules.wrappedValue.travelCredit { return cap }
            return 0
        }, set: { cap in
            var next = rules.wrappedValue
            next.travelCredit = .cappedPerDay(seconds: cap)
            rules.wrappedValue = next
        })
    }

    /// `8:15 h`
    static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d h", seconds / 3600, seconds % 3600 / 60)
    }
}

/// A rule that can be off (`nil`) or hold a duration: toggle plus stepper (or time picker).
private struct OptionalSecondsRow: View {
    let title: LocalizedStringKey
    let detail: String
    @Binding var value: Int?
    let initial: Int
    let range: ClosedRange<Int>
    let toggleID: String
    let valueID: String
    var step = 900
    var hours = false
    var asTime = false
    var minus = false

    var body: some View {
        Toggle(isOn: Binding(get: { value != nil }, set: { value = $0 ? initial : nil })) {
            Text(title)
            Text("\(detail) · \(summary)").font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .accessibilityIdentifier(toggleID)
        if let current = value {
            if asTime {
                DatePicker("Beginn", selection: TimeOfDay.binding(seconds, on: .today()), displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier(valueID)
            } else {
                Stepper(value: seconds, in: range, step: step) {
                    LabeledContent("Wert", value: text(current))
                }
                .accessibilityIdentifier(valueID)
            }
        }
    }

    private var seconds: Binding<Int> {
        Binding(get: { value ?? initial }, set: { value = $0 })
    }

    private var summary: String {
        guard let current = value else { return String(localized: "aus") }
        return asTime ? String(localized: "ab \(HoursFormat.clock(current))") : text(current)
    }

    private func text(_ seconds: Int) -> String {
        let sign = minus ? "−" : (hours ? "+" : "")
        return hours ? "\(sign)\(seconds / 3600) h" : ComplianceRulesView.clock(seconds)
    }
}
