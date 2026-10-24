import SwiftUI
import TokiCore

/// Quick area of an empty documented day: vacation, compensation day (overtime reduction) and,
/// via the sheet below, a replacement rest day.
struct DocumentedQuickSection: View {
    @Environment(AppStore.self) private var store
    let date: LocalDate
    let finish: () -> Void
    let chooseRest: () -> Void

    var body: some View {
        Section {
            HStack(spacing: 8) {
                ForEach([EntryKind.vacation, .overtimeReduction], id: \.self) { kind in
                    RestQuickButton(title: kind.name(documented: true), symbol: kind.symbol, id: "quick-\(kind.rawValue)") {
                        store.addDayType(kind, on: date)
                        finish()
                    }
                }
                RestQuickButton(title: EntryKind.replacementRest.localizedName, symbol: EntryKind.replacementRest.symbol,
                                id: "quickReplacementRest", action: chooseRest)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } header: {
            Text("Schnell eintragen")
        }
    }
}

/// One of the three quick buttons; the chosen one has a blue frame.
struct RestQuickButton: View {
    let title: String
    let symbol: String
    let id: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.footnote.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.primary : Theme.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(selected ? Theme.selectedFill : Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14))
            .overlay { if selected { RoundedRectangle(cornerRadius: 14).stroke(Theme.accent, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Books a replacement rest day: the quick buttons with "Ersatzruhetag" chosen, the open
/// obligations before `date` to pick from, a preview of what booking does and the free Sundays.
struct ReplacementRestSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let date: LocalDate
    let booked: () -> Void
    @State private var selected: LocalDate?

    private var obligations: [RestObligation] { store.openObligations.filter { $0.workDate < date } }

    var body: some View {
        NavigationStack {
            Form {
                quickSection
                if obligations.isEmpty {
                    Section {
                        Text("Keine offenen Ersatzruhetage. Sie entstehen durch Arbeit an einem Sonntag oder gesetzlichen Feiertag.")
                            .foregroundStyle(Theme.secondaryText)
                            .accessibilityIdentifier("noOpenObligations")
                    }
                } else {
                    Section {
                        ForEach(obligations, id: \.workDate) { row($0) }
                    } header: {
                        Text("Für welchen Einsatz?")
                    } footer: {
                        Text("Gesetzliche Frist: 2 bzw. 8 Wochen, der Einsatztag zählt mit (§ 11 Abs. 3). Letzter Termin ist immer ein Werktag.")
                    }
                    if let obligation = obligations.first(where: { $0.workDate == selected }) {
                        RestPreviewSection(date: date, obligation: obligation)
                    }
                }
                freeSundaysSection
            }
            .compactTitle(DateText.title(date))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Eintragen") {
                        guard let selected else { return }
                        store.bookReplacementRest(on: date, for: selected)
                        store.showToast(String(localized: "Gespeichert"))
                        dismiss()
                        booked()
                    }
                    .disabled(selected == nil)
                    .accessibilityIdentifier("restBook")
                }
            }
            .onAppear { selected = selected ?? obligations.first?.workDate }
        }
    }

    /// The same three buttons as on the empty day; vacation and compensation day book at once.
    private var quickSection: some View {
        Section {
            HStack(spacing: 8) {
                ForEach([EntryKind.vacation, .overtimeReduction], id: \.self) { kind in
                    RestQuickButton(title: kind.name(documented: true), symbol: kind.symbol, id: "restSheet-\(kind.rawValue)") {
                        store.addDayType(kind, on: date)
                        dismiss()
                        booked()
                    }
                }
                RestQuickButton(title: EntryKind.replacementRest.localizedName, symbol: EntryKind.replacementRest.symbol,
                                id: "restSheet-replacementRest", selected: true) {}
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } header: {
            Text("Schnell eintragen")
        }
    }

    /// Radio circle, work day and basis, and the deadline on the right (orange for the nearest,
    /// red once passed).
    private func row(_ obligation: RestObligation) -> some View {
        let day = store.day(obligation.workDate)
        let work = DayAccounting.account(day, settings: store.settings, homeZone: store.homeZone).legalWorkSeconds
        let kind = obligation.isHoliday ? String(localized: "Feiertagsarbeit") : String(localized: "Sonntagsarbeit")
        let chosen = selected == obligation.workDate
        let nearest = obligation.workDate == obligations.min(by: { $0.due < $1.due })?.workDate
        let basis = day.review?.workBasis.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Button { selected = obligation.workDate } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen ? Theme.accent : Theme.secondaryText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(DateText.weekdayShort(obligation.workDate)) \(DateText.dayMonth(obligation.workDate)) · \(kind)")
                        .foregroundStyle(.primary)
                    Text(basis.isEmpty ? Hours.text(work)
                         : String(localized: "\(Hours.text(work)) · Grundlage: \(basis)"))
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("fällig bis").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text("\(DateText.weekdayShort(obligation.due)) \(DateText.dayMonth(obligation.due))")
                        .font(.subheadline.weight(nearest ? .semibold : .regular))
                        .foregroundStyle(obligation.due < .today() ? Theme.negativeText : (nearest ? Theme.weekend : .primary))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("obligation-\(obligation.workDate.iso)")
    }

    /// "Freie Sonntage 2027 · mindestens 15 pro Jahr (§ 11 Abs. 1) · 17 bisher".
    private var freeSundaysSection: some View {
        let result = RestPreview.freeSundays(year: date.year, through: date, days: Array(store.days.values),
                                             settings: store.settings, homeZone: store.homeZone)
        let min = RestPreview.requiredFreeSundays
        return Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Freie Sonntage \(String(date.year))")
                    Text("mindestens \(min) pro Jahr (§ 11 Abs. 1)").font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(result.freeSoFar)").font(.title3.weight(.semibold).monospacedDigit())
                    Text("bisher").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                .foregroundStyle(result.free >= min ? Color.primary : Theme.weekend)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("freeSundays")
        }
    }
}

/// What booking does: the account debit with its reason, the free stretch around the day and the
/// obligations left; a warning when the day does not fulfil the obligation.
private struct RestPreviewSection: View {
    @Environment(AppStore.self) private var store
    let date: LocalDate
    let obligation: RestObligation

    var body: some View {
        var record = store.day(date)
        record.entries.append(AppStore.replacementRestEntry(for: obligation.workDate))
        var all = store.days
        all[date] = record
        let afterBooking = RestObligations.all(days: Array(all.values), settings: store.settings, homeZone: store.homeZone)
        let fulfils = afterBooking.first { $0.workDate == obligation.workDate }?.fulfilledOn == date
        let stillOpen = afterBooking.filter { $0.fulfilledOn == nil }.count
        let free = RestPreview.freeStretch(around: date, days: Array(store.days.values), homeZone: store.homeZone)
        let freeEnough = free.isLongEnough
        let delta = store.overtime(record)
        return Section("Vorschau") {
            LabeledContent("Zeitkonto") {
                Text(debitText(delta)).monospacedDigit()
                    .foregroundStyle(delta < 0 ? Theme.negativeText : Theme.secondaryText)
                    .accessibilityIdentifier("restPreviewDebit")
            }
            LabeledContent("Zusammenhängend frei") {
                Text("\(range(free)) \(freeEnough ? "✓" : "")").monospacedDigit()
                    .foregroundStyle(freeEnough ? Theme.positiveText : Theme.weekend)
                    .accessibilityIdentifier("restPreviewFree")
            }
            LabeledContent("Danach offen") {
                Text(stillOpen == 1 ? String(localized: "1 Ersatzruhetag") : String(localized: "\(stillOpen) Ersatzruhetage"))
                    .accessibilityIdentifier("restPreviewRemaining")
            }
            if !fulfils {
                Label("Dieser Tag erfüllt die Pflicht nicht: nach der Frist, ein Sonntag oder Feiertag, oder es wurde gearbeitet.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.weekend)
                    .accessibilityIdentifier("restPreviewNotFulfilled")
            }
        }
    }

    /// "−5:00 h (Tagessoll Fr)" when the rest day debits the day's target.
    private func debitText(_ delta: Int) -> String {
        let target = store.day(date).targetSeconds
        let hours = "\(StatementFormat.signed(delta)) h"
        guard delta < 0, -delta == target else { return hours }
        return String(localized: "\(hours) (Tagessoll \(DateText.weekdayShort(date)))")
    }

    /// "Do 16:45 – Sa 08:00" in the home zone, with the date when the stretch is a week or longer;
    /// "Do 16:45 – bis auf Weiteres" while no work is recorded after the day.
    private func range(_ stretch: FreeStretch) -> String {
        let long = (stretch.duration ?? 0) >= 6 * 86_400
        let start = stretch.start.map { DateText.weekdayClock($0, zone: store.homeZone, withDate: long) }
        let end = stretch.end.map { DateText.weekdayClock($0, zone: store.homeZone, withDate: long) }
        switch (start, end) {
        case let (start?, end?): return "\(start) – \(end)"
        case let (start?, nil): return String(localized: "\(start) – bis auf Weiteres")
        case let (nil, end?): return String(localized: "bis \(end)")
        case (nil, nil): return String(localized: "bis auf Weiteres")
        }
    }
}
