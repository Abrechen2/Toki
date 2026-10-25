import SwiftUI
import TokiCore

/// Bottom bar of the month list's selection mode (artboard 8c): "3 Tage ausgewählt", the office
/// day as the main action (each day with its own weekday's schedule), "Wie <letzter Arbeitstag>"
/// and the own presets.
struct DaySelectionBar: View {
    @Environment(AppStore.self) private var store
    let dates: [LocalDate]
    /// Called after booking with the number of booked days and how to undo it (nil when nothing
    /// was booked).
    let booked: ((count: Int, undo: () -> Void)?) -> Void

    var body: some View {
        let settings = store.settings
        let offices = dates.compactMap { Presets.office(for: $0, settings: settings) }
        let lastDay = dates.first.flatMap { Presets.lastWorkday(before: $0, days: store.days) }
        let allDocumented = !dates.isEmpty && dates.allSatisfy { settings.compliance?.documents($0) == true }
        // Travel or foreign zones only where every selected day is documented, as on the empty day.
        let lastPreset = settings.presets.lastDayEnabled ? lastDay.flatMap { day in
            store.days[day].flatMap { Presets.preset(from: $0, name: "", homeZone: store.homeZone) }
        }.flatMap { allDocumented || !$0.needsDocumentation ? $0 : nil } : nil
        let own = settings.presets.own.filter { allDocumented || !$0.needsDocumentation }
        let clock = settings.compliance?.isOn == true
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(dates.count == 1 ? String(localized: "1 Tag ausgewählt") : String(localized: "\(dates.count) Tage ausgewählt"))
                    .font(.headline)
                    .accessibilityIdentifier("selectionCount")
                Spacer()
                if let range { Text(range).font(.footnote).foregroundStyle(Theme.secondaryText) }
            }
            Button {
                finish(store.fill(dates, source: .office) { Presets.office(for: $0, settings: settings) })
            } label: {
                Text(officeTitle(offices, clock: clock)).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .disabled(offices.isEmpty)
            .accessibilityIdentifier("bookOffice")
            // Only what can be booked: no empty, nearly invisible disabled pills.
            if lastPreset != nil || !own.isEmpty {
                HStack(spacing: 8) {
                    if let lastDay, let lastPreset {
                        Button {
                            finish(store.fill(dates, source: .lastDay(lastDay)) { _ in lastPreset })
                        } label: {
                            Text(PresetText.title(.lastDay(lastDay), preset: lastPreset))
                                .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("bookLastDay")
                    }
                    if !own.isEmpty {
                        Menu {
                            ForEach(own) { preset in
                                Button(preset.name) { finish(store.fill(dates, source: .own(preset.id)) { _ in preset }) }
                            }
                        } label: {
                            Text("Andere Vorlage …").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("bookOtherPreset")
                    }
                }
            }
            if breakViolations > 0 {
                Label(breakViolations == 1 ? String(localized: "1 Tag würde gegen § 4 verstoßen (Pause fehlt)")
                      : String(localized: "\(breakViolations) Tage würden gegen § 4 verstoßen (Pause fehlt)"),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.warningText)
                    .accessibilityIdentifier("selectionBreakNotice")
            }
            Text(footer).font(.caption).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            if dates.contains(where: { settings.handedInStatement(covering: $0, homeZone: store.homeZone) != nil }) {
                Label("Ein Tag liegt in einem Monat, dessen Nachweis schon gesendet ist. Änderungen erscheinen im nächsten Abschluss als Korrektur.",
                      systemImage: "info.circle")
                    .font(.caption).foregroundStyle(Theme.warningText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("selectionSentNotice")
            }
        }
        .disabled(dates.isEmpty)
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    /// Selected days whose office day would break § 4 (no or too short a break) — said before booking.
    private var breakViolations: Int {
        dates.filter { date in
            guard let office = Presets.office(for: date, settings: store.settings) else { return false }
            let codes = store.presetViolations(office, on: date)
            return codes.contains(.breakTotal) || codes.contains(.continuousWork)
        }.count
    }

    /// "Als Bürotag eintragen · je 8:15" when every day gets the same hours.
    private func officeTitle(_ offices: [WorkPreset], clock: Bool) -> String {
        let hours = Set(offices.map(\.workSeconds))
        guard hours.count == 1, let each = hours.first else { return String(localized: "Als Bürotag eintragen") }
        return String(localized: "Als Bürotag eintragen · je \(Hours.plain(each, clock: clock))")
    }

    /// "Di 25.05.–Do 27.05.", or the one date.
    private var range: String? {
        guard let first = dates.first, let last = dates.last else { return nil }
        let start = "\(DateText.weekdayShort(first)) \(DateText.dayMonth(first))"
        return first == last ? start : "\(start)–\(DateText.weekdayShort(last)) \(DateText.dayMonth(last))"
    }

    /// "Nur leere Tage." plus, in the documentation mode, that past days count as entered late today.
    private var footer: String {
        let today = LocalDate.today()
        let late = dates.contains { date in
            guard let policy = store.settings.compliance, let rules = policy.version(on: date)?.rules,
                  rules.lateEntryAfterDays > 0 else { return false }
            return date.days(until: today) >= rules.lateEntryAfterDays
        }
        guard late else { return String(localized: "Nur leere Tage.") }
        return String(localized: "Nur leere Tage. Die Tage gelten als nachgetragen (heute, \(DateText.dayMonth(today))).")
    }

    private func finish(_ result: (count: Int, undo: () -> Void)?) {
        booked(result)
    }
}
