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
                    quickButton(kind.name(documented: true), kind.symbol, id: "quick-\(kind.rawValue)") {
                        store.addDayType(kind, on: date)
                        finish()
                    }
                }
                quickButton(EntryKind.replacementRest.localizedName, EntryKind.replacementRest.symbol,
                            id: "quickReplacementRest", action: chooseRest)
            }
        } header: {
            Text("Schnell eintragen")
        }
    }

    private func quickButton(_ title: String, _ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.caption)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(id)
    }
}

/// Lists the open replacement-rest obligations before `date`, previews what booking does and books it.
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
                        preview(obligation)
                    }
                }
                freeSundaysRow
            }
            .navigationTitle(DateText.long(date))
            .navigationBarTitleDisplayMode(.inline)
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

    private func row(_ obligation: RestObligation) -> some View {
        let day = store.day(obligation.workDate)
        let work = DayAccounting.account(day, settings: store.settings, homeZone: store.homeZone).legalWorkSeconds
        let kind = obligation.isHoliday ? String(localized: "Feiertagsarbeit") : String(localized: "Sonntagsarbeit")
        return Button { selected = obligation.workDate } label: {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(DateText.weekdayShort(obligation.workDate)) \(DateText.dayMonth(obligation.workDate)) · \(kind) \(HoursFormat.plain(work))")
                        .foregroundStyle(.primary)
                    if let basis = day.review?.workBasis, !basis.isEmpty {
                        Text("Grundlage: \(basis)").font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                    Text("fällig bis \(DateText.weekdayShort(obligation.due)) \(DateText.dayMonth(obligation.due))")
                        .font(.caption)
                        .foregroundStyle(obligation.due < .today() ? Theme.negative : Theme.weekend)
                }
                Spacer()
                if selected == obligation.workDate { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("obligation-\(obligation.workDate.iso)")
    }

    /// What booking does: the account debit, whether it fulfils the obligation and the free time around.
    private func preview(_ obligation: RestObligation) -> some View {
        var record = store.day(date)
        record.entries.append(AppStore.replacementRestEntry(for: obligation.workDate))
        var all = store.days
        all[date] = record
        let afterBooking = RestObligations.all(days: Array(all.values), settings: store.settings, homeZone: store.homeZone)
        let fulfils = afterBooking.first { $0.workDate == obligation.workDate }?.fulfilledOn == date
        let stillOpen = afterBooking.filter { $0.fulfilledOn == nil }.count
        let free = RestPreview.contiguousFree(around: date, days: Array(store.days.values), homeZone: store.homeZone)
        let freeEnough = Int(free.duration) >= RestPreview.requiredFreeSeconds
        let delta = store.overtime(record)
        return Section("Vorschau") {
            LabeledContent("Zeitkonto") {
                Text(HoursFormat.signed(delta)).monospacedDigit().accessibilityIdentifier("restPreviewDebit")
            }
            LabeledContent("Zusammenhängend frei") {
                Text("\(HoursFormat.plain(Int(free.duration))) \(freeEnough ? "✓" : "")").monospacedDigit()
                    .accessibilityIdentifier("restPreviewFree")
            }
            LabeledContent("Danach offen") {
                Text(openAfter(stillOpen)).accessibilityIdentifier("restPreviewRemaining")
            }
            if !fulfils {
                Label("Dieser Tag erfüllt die Pflicht nicht: nach der Frist, ein Sonntag oder Feiertag, oder es wurde gearbeitet.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.weekend)
                    .accessibilityIdentifier("restPreviewNotFulfilled")
            }
        }
    }

    private func openAfter(_ count: Int) -> String {
        count == 1 ? String(localized: "1 Ersatzruhetag") : String(localized: "\(count) Ersatzruhetage")
    }

    private var freeSundaysRow: some View {
        let result = RestPreview.freeSundays(year: date.year, through: date, days: Array(store.days.values),
                                             settings: store.settings, homeZone: store.homeZone)
        let min = RestPreview.requiredFreeSundays
        return Section {
            Label("Freie Sonntage \(String(date.year)): \(result.free) (mindestens \(min))",
                  systemImage: result.free >= min ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(result.free >= min ? Theme.secondaryText : Theme.weekend)
                .accessibilityIdentifier("freeSundays")
        }
    }
}
