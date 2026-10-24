import SwiftUI
import TokiCore

/// Sections of "Job bearbeiten" for the optional "Arbeitszeitnachweis nach ArbZG" mode.
struct ComplianceSettingsSections: View {
    @Binding var settings: Settings
    /// The settings before this edit, for what the edit does to the account.
    var saved: Settings
    /// Stored days, for the warning about past workdays without an entry.
    var days: [DayRecord] = []

    var body: some View {
        Section {
            Toggle("Nachweis nach ArbZG", isOn: switchBinding)
                .accessibilityIdentifier("complianceToggle")
            if settings.compliance != nil, isOn {
                lockableDate("Nachweis ab", documentationFrom, locked: settings.isDocumentationStartLocked,
                             id: "documentationFrom")
                lockableDate("Kontoregeln ab", accountRulesFrom, locked: settings.isAccountStartLocked,
                             id: "accountRulesFrom")
                missingWorkdaysWarning
            }
        } header: {
            Text("Arbeitszeitnachweis")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if settings.switchOffRemovesDocumentation {
                    Text("Aus: Der Nachweis wird komplett entfernt. Alle Tage zählen wieder wie vor dem Einschalten.")
                } else {
                    Text("Aus: Ab heute zählt Toki wieder wie vor dem Einschalten. Tage bis gestern behalten die Regeln des Nachweises, weil es dafür schon Monatsnachweise gibt.")
                }
                lockHint
            }
        }
        if isOn {
            Section {
                scheduleChangesLink
                NavigationLink {
                    ComplianceRulesView(settings: $settings)
                } label: {
                    TitleWithSubtitle(title: "Regeln fürs Zeitkonto", subtitle: RulesText.account(currentRules))
                }
                .accessibilityIdentifier("complianceRules")
                NavigationLink {
                    ComplianceRulesView(settings: $settings)
                } label: {
                    TitleWithSubtitle(title: "Prüfung und Monatsabschluss", subtitle: RulesText.check(currentRules))
                }
                .accessibilityIdentifier("complianceCheckRules")
            } header: {
                Text("Vereinbarung mit dem Arbeitgeber")
            } footer: {
                Text("Die gesetzlichen Grenzen (10 h, Pausen, 11 h Ruhezeit) sind fest. Alles andere stellst du so ein, wie es mit deinem Arbeitgeber vereinbart ist.")
            }
            openingBalanceSection
        } else if !settings.scheduleChanges.isEmpty {
            // Switched off with statements (or older data): planned changes still set the target of new
            // days, so they stay reachable.
            Section {
                scheduleChangesLink
            } footer: {
                Text("Geplante Wochenplan-Änderungen gelten auch ohne Nachweis für neue Tage ab ihrem Datum.")
            }
        }
    }

    private var scheduleChangesLink: some View {
        NavigationLink {
            ScheduleChangesView(settings: $settings)
        } label: {
            TitleWithSubtitle(title: "Wochenplan", subtitle: scheduleSummary)
        }
        .accessibilityIdentifier("scheduleChanges")
    }

    private var isOn: Bool { settings.compliance?.isOn ?? false }
    private var currentRules: ComplianceRules { settings.compliance?.currentRules ?? ComplianceRules() }

    private var switchBinding: Binding<Bool> {
        Binding(get: { isOn }, set: { on in
            if on {
                settings.switchComplianceOn(today: LocalDate.today())
            } else {
                settings.switchComplianceOff(today: LocalDate.today())
            }
        })
    }

    private var documentationFrom: Binding<LocalDate> {
        Binding(get: { settings.compliance?.documentationStart ?? LocalDate.today() },
                set: { settings.setDocumentationStart($0) })
    }

    private var accountRulesFrom: Binding<LocalDate> {
        Binding(get: { settings.compliance?.accountStart ?? LocalDate.today() },
                set: { settings.setAccountStart($0) })
    }

    /// A date inside a month that already has a statement is shown, not edited (ruling F5); an
    /// editable date cannot be moved into such a month.
    @ViewBuilder private func lockableDate(_ title: LocalizedStringKey, _ date: Binding<LocalDate>, locked: Bool,
                                           id: String) -> some View {
        if locked {
            LabeledContent(title, value: date.wrappedValue.display)
                .accessibilityIdentifier(id)
        } else if let first = settings.firstUnlockedDate {
            DatePicker(title, selection: LocalDate.binding(date), in: first.date()..., displayedComponents: .date)
                .accessibilityIdentifier(id)
        } else {
            DatePicker(title, selection: LocalDate.binding(date), displayedComponents: .date)
                .accessibilityIdentifier(id)
        }
    }

    /// What the edit does to the account (ruling R3 makes past workdays without an entry count
    /// −target): the newly counted missing workdays, and the change of every other day.
    @ViewBuilder private var missingWorkdaysWarning: some View {
        let change = OvertimeAccount.change(days: days, from: saved, to: settings, homeZone: settings.homeZone)
        if let first = change.newlyMissing.first {
            let total = change.newlyMissing.reduce(0) { $0 + $1.seconds }
            Label("\(change.newlyMissing.count) Werktage ohne Eintrag seit \(first.date.display) werden mit \(hours(total)) gezählt. Trag sie nach (z. B. Urlaub, Krank) oder wähle ein späteres Startdatum.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Theme.weekend)
                .accessibilityIdentifier("missingWorkdaysWarning")
        }
        if change.otherSeconds != 0 {
            Text("Weitere Tage ändern sich durch die neuen Einstellungen um \(hours(change.otherSeconds)).")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityIdentifier("accountChangeNote")
        }
    }

    /// "−8:30 h" while the mode is on (its screens use clock values), else "−8h 30m".
    private func hours(_ seconds: Int) -> String {
        isOn ? "\(StatementFormat.signed(seconds)) h" : HoursFormat.signed(seconds)
    }

    @ViewBuilder private var lockHint: some View {
        if let locked = settings.lockedThrough {
            Text("Bis \(locked.display) gibt es Monatsnachweise: Daten bis dahin sind gesperrt.")
                .accessibilityIdentifier("lockHint")
        }
    }

    /// "39:00 h · ab 01.01.2027: 38:00 h".
    private var scheduleSummary: String {
        let current = ScheduleText.weekly(settings.schedule(on: LocalDate.today()))
        guard let next = settings.scheduleChanges.filter({ $0.from > LocalDate.today() }).min(by: { $0.from < $1.from })
        else { return current }
        return String(localized: "\(current) · ab \(next.from.display): \(ScheduleText.weekly(next.schedule))")
    }

    // MARK: Opening balance

    @ViewBuilder private var openingBalanceSection: some View {
        Section {
            if let opening = settings.compliance?.openingBalance {
                lockableDate("Zeitkonto am", openingDateBinding(fallback: opening.date),
                             locked: settings.isOpeningBalanceLocked, id: "openingDate")
                if settings.isOpeningBalanceLocked {
                    LabeledContent("Stand in Stunden", value: StatementFormat.signed(opening.seconds))
                        .accessibilityIdentifier("openingHours")
                } else {
                    LabeledContent("Stand in Stunden") {
                        TextField("0", value: hoursBinding(opening), format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                    }
                    .accessibilityIdentifier("openingHours")
                }
                if let confirmed = opening.confirmedOn {
                    LabeledContent("bestätigt am", value: confirmed.display)
                } else {
                    Button("Als bestätigt markieren") {
                        settings.compliance?.openingBalance?.confirmedOn = LocalDate.today()
                    }
                    .accessibilityIdentifier("confirmOpening")
                    Text("noch nicht bestätigt").font(.caption).foregroundStyle(Theme.weekend)
                }
            } else {
                Button("Startsaldo festlegen") {
                    settings.addOpeningBalance(today: LocalDate.today())
                }
                .accessibilityIdentifier("addOpeningBalance")
            }
        } header: {
            Text("Startsaldo")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Stand des Zeitkontos am Tag vor den Kontoregeln. Nach Prüfung bestätigen; eine Änderung nimmt die Bestätigung zurück.")
                lockHint
            }
        }
    }

    /// Changing the date or value withdraws an earlier confirmation.
    private func openingDateBinding(fallback: LocalDate) -> Binding<LocalDate> {
        Binding(get: { settings.compliance?.openingBalance?.date ?? fallback },
                set: { settings.setOpeningBalanceDate($0) })
    }

    private func hoursBinding(_ opening: OpeningBalance) -> Binding<Double> {
        Binding(get: { Double(settings.compliance?.openingBalance?.seconds ?? opening.seconds) / 3600 },
                set: { hours in
                    guard let seconds = Safe.seconds(hours: hours, limitHours: 100_000, allowNegative: true) else { return }
                    settings.setOpeningBalanceSeconds(seconds)
                })
    }
}

/// A settings row title with a grey line below, e.g. the live summary of the rules.
private struct TitleWithSubtitle: View {
    let title: LocalizedStringKey
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(subtitle).font(.caption).foregroundStyle(Theme.secondaryText)
        }
    }
}
