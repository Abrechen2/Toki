import SwiftUI
import TokiCore

/// Sections of "Job bearbeiten" for the optional "Arbeitszeitnachweis nach ArbZG" mode.
struct ComplianceSettingsSections: View {
    @Binding var settings: Settings

    var body: some View {
        Section {
            Toggle("Nachweis nach ArbZG", isOn: switchBinding)
                .accessibilityIdentifier("complianceToggle")
            if let open = settings.compliance?.openVersion, isOn {
                DatePicker("Nachweis ab", selection: LocalDate.binding(documentationFrom(open)), displayedComponents: .date)
                    .accessibilityIdentifier("documentationFrom")
                DatePicker("Kontoregeln ab", selection: LocalDate.binding(accountRulesFrom(open)), displayedComponents: .date)
                    .accessibilityIdentifier("accountRulesFrom")
            }
        } header: {
            Text("Arbeitszeitnachweis")
        } footer: {
            Text("Aus: Toki arbeitet wie bisher. Tage vor dem Startdatum behalten ihre alten Regeln.")
        }
        if isOn {
            Section {
                NavigationLink {
                    ScheduleChangesView(settings: $settings)
                } label: {
                    LabeledContent("Wochenplan", value: scheduleSummary)
                }
                .accessibilityIdentifier("scheduleChanges")
                NavigationLink {
                    ComplianceRulesView(settings: $settings)
                } label: {
                    LabeledContent("Regeln", value: String(localized: "Zeitkonto, Prüfung, Abschluss"))
                }
                .accessibilityIdentifier("complianceRules")
            } header: {
                Text("Vereinbarung mit dem Arbeitgeber")
            } footer: {
                Text("Die gesetzlichen Grenzen (10 h, Pausen, 11 h Ruhezeit) sind fest. Alles andere stellst du so ein, wie es mit deinem Arbeitgeber vereinbart ist.")
            }
            openingBalanceSection
        }
    }

    private var isOn: Bool { settings.compliance?.isOn ?? false }

    private var switchBinding: Binding<Bool> {
        Binding(get: { isOn }, set: { on in
            if on {
                settings.switchComplianceOn(today: LocalDate.today())
            } else {
                settings.compliance?.switchOff(today: LocalDate.today())
            }
        })
    }

    private func documentationFrom(_ open: PolicyVersion) -> Binding<LocalDate> {
        Binding(get: { settings.compliance?.openVersion?.documentationFrom ?? open.documentationFrom },
                set: { settings.compliance?.setDocumentationFrom($0) })
    }

    private func accountRulesFrom(_ open: PolicyVersion) -> Binding<LocalDate> {
        Binding(get: { settings.compliance?.openVersion?.accountRulesFrom ?? open.accountRulesFrom },
                set: { settings.compliance?.setAccountRulesFrom($0) })
    }

    private var scheduleSummary: String {
        let current = HoursFormat.plain(settings.schedule(on: LocalDate.today()).weeklyTargetSeconds)
        guard let next = settings.scheduleChanges.filter({ $0.from > LocalDate.today() }).min(by: { $0.from < $1.from })
        else { return current }
        return String(localized: "\(current) · ab \(next.from.display): \(HoursFormat.plain(next.schedule.weeklyTargetSeconds))")
    }

    // MARK: Opening balance

    @ViewBuilder private var openingBalanceSection: some View {
        Section {
            if let opening = settings.compliance?.openingBalance {
                DatePicker("Zeitkonto am", selection: LocalDate.binding(openingBinding(\.date, fallback: opening.date)),
                           displayedComponents: .date)
                    .accessibilityIdentifier("openingDate")
                LabeledContent("Stand in Stunden") {
                    TextField("0", value: hoursBinding(opening), format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityIdentifier("openingHours")
                if let confirmed = opening.confirmedOn {
                    LabeledContent("bestätigt am", value: confirmed.display)
                } else {
                    Button("Als bestätigt markieren") {
                        settings.compliance?.openingBalance?.confirmedOn = LocalDate.today()
                    }
                    .accessibilityIdentifier("confirmOpening")
                    Text("noch nicht bestätigt").font(.caption).foregroundStyle(Theme.secondaryText)
                }
            } else {
                Button("Startsaldo festlegen") {
                    let start = settings.compliance?.openVersion?.accountRulesFrom ?? LocalDate.today()
                    settings.compliance?.openingBalance = OpeningBalance(date: start.adding(days: -1), seconds: 0)
                }
                .accessibilityIdentifier("addOpeningBalance")
            }
        } header: {
            Text("Startsaldo")
        } footer: {
            Text("Stand des Zeitkontos am Tag vor den Kontoregeln. Nach Prüfung bestätigen; eine Änderung nimmt die Bestätigung zurück.")
        }
    }

    /// Changing the date or value withdraws an earlier confirmation.
    private func openingBinding(_ path: WritableKeyPath<OpeningBalance, LocalDate>, fallback: LocalDate) -> Binding<LocalDate> {
        Binding(get: { settings.compliance?.openingBalance?[keyPath: path] ?? fallback },
                set: {
                    settings.compliance?.openingBalance?[keyPath: path] = $0
                    settings.compliance?.openingBalance?.confirmedOn = nil
                })
    }

    private func hoursBinding(_ opening: OpeningBalance) -> Binding<Double> {
        Binding(get: { Double(settings.compliance?.openingBalance?.seconds ?? opening.seconds) / 3600 },
                set: { hours in
                    guard let seconds = Safe.seconds(hours: hours, limitHours: 100_000, allowNegative: true) else { return }
                    settings.compliance?.openingBalance?.seconds = seconds
                    settings.compliance?.openingBalance?.confirmedOn = nil
                })
    }
}
