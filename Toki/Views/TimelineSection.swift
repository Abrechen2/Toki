import SwiftUI
import TokiCore

/// Day summary of a documented day in one row: target, working time by law (red over 10 h),
/// credit and balance.
struct DocumentedSummarySection: View {
    @Environment(AppStore.self) private var store
    /// The day as it would be saved (credit and corrections applied).
    let record: DayRecord

    var body: some View {
        let account = store.account(record)
        let delta = store.overtime(record)
        // Travel that counts as working time is part of "Arbeit ArbZG"; only passive travel gets
        // its own column.
        let passive = account.passiveTravelSeconds
        Section {
            HStack(alignment: .top, spacing: 6) {
                if passive == 0 {
                    SummaryValue(title: "Soll", value: StatementFormat.hours(store.target(record)), id: "dayTarget")
                }
                SummaryValue(title: "Arbeit ArbZG", value: StatementFormat.hours(account.legalWorkSeconds), id: "dayLegalWork",
                             color: account.legalWorkSeconds > Self.maxDailySeconds ? Theme.negativeText : .primary)
                if passive > 0 {
                    SummaryValue(title: "Reise passiv", value: StatementFormat.hours(passive), id: "dayTravel",
                                 color: Theme.travelText)
                }
                SummaryValue(title: "Gutschrift", value: StatementFormat.hours(account.creditSeconds), id: "dayCredit")
                SummaryValue(title: "Saldo", value: StatementFormat.signed(delta), id: "dayDelta",
                             color: Theme.overtimeColor(delta))
            }
            if passive > 0 {
                let credited = account.creditedTravelSeconds - account.legalTravelSeconds
                Text("Soll \(StatementFormat.hours(store.target(record))) · Reise gutgeschrieben \(StatementFormat.hours(credited))")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("dayTarget")
            }
            if account.legalTravelSeconds > 0 {
                Text("Reise \(StatementFormat.hours(account.legalTravelSeconds)) zählt als Arbeitszeit und ist in „Arbeit ArbZG“ enthalten.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("dayLegalTravel")
            }
            if record.credit != nil {
                Text("Gutschrift: +1 Urlaubstag, der Tag zählt 0 Überstunden.")
                    .font(.caption).foregroundStyle(Theme.positiveText)
            }
        }
    }

    /// § 3 ArbZG: more than 10 hours a day is a violation.
    private static let maxDailySeconds = 36_000
}

private struct SummaryValue: View {
    let title: LocalizedStringKey
    let value: String
    let id: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(Theme.secondaryText).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Timeline of a documented day: blocks with coloured bars, their breaks, free time between blocks
/// and the gaps of a first-to-last location entry, which the user answers as work or pause.
struct TimelineSection: View {
    @Environment(AppStore.self) private var store
    @Binding var record: DayRecord
    let edit: (TimeEntry) -> Void
    let addBlock: () -> Void
    let addBreak: () -> Void
    let addDayType: (EntryKind) -> Void
    /// A timed entry of this category (separate time), next to the blocks of the day.
    var addCategory: (EntryCategory) -> Void = { _ in }
    /// Toki asks about passive travel: the footer explains why.
    var asksForTravel = false
    /// Rest until the next work start, named in the footer.
    var restAfter: RestAfter? = nil

    var body: some View {
        let rows = TimelineRow.rows(for: record, home: store.homeZone)
        Section {
            ForEach(rows) { row in
                switch row {
                case .block(let block): blockRow(block)
                case .gap(let start, let end): gapRow(start, end)
                case .other(let entry):
                    Button { edit(entry) } label: { otherRow(entry).foregroundStyle(.primary) }
                        .swipeActions { deleteButton(entry.id) }
                }
            }
            // "+ Block" and "+ Pause" as two wide buttons, the day type below (never cut off).
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: addBlock) { Label("Block", systemImage: "plus").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("addBlock")
                    Button(action: addBreak) { Label("Pause", systemImage: "plus").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("addBreak")
                        .disabled(!rows.contains { if case .block(let block) = $0 { return block.end != nil } else { return false } })
                }
                Menu {
                    ForEach(EntryKind.legacyPickable.filter { !$0.hasTimes || $0 == .appointment }, id: \.self) { kind in
                        Button { addDayType(kind) } label: {
                            Label(kind.name(documented: true), systemImage: kind.symbol)
                        }
                    }
                    if !store.settings.categories.isEmpty {
                        Divider()
                        ForEach(store.settings.categories) { category in
                            Button { addCategory(category) } label: {
                                Label(category.name, systemImage: "tag")
                            }
                            .accessibilityIdentifier("addCategory-\(category.name)")
                        }
                    }
                } label: {
                    Label("Tagesart", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("addDayType")
            }
            .buttonStyle(.bordered)
            .font(.subheadline)
            .lineLimit(1)
        } header: {
            header(rows)
        } footer: {
            if asksForTravel {
                // The list on its own line, so "Ruhezeit" is not hyphenated at a line end.
                Text("Im Alltag gibt es nur „Arbeit“. Toki fragt nach Reisezeit erst, wenn sie etwas ändert:\nüber 10 h, Pausen, Ruhezeit, Sonn- und Feiertage.")
            } else if let restAfter {
                Text("\(RestText.footer(restAfter)) Zeitzone automatisch vom iPhone, änderbar.")
                    .accessibilityIdentifier("restAfter")
            } else {
                Text("Zeiten in Ortszeit; die Zeitzone kommt vom iPhone und ist pro Block änderbar.")
            }
        }
    }

    /// "Zeitleiste · Ortszeit GST" when every block is in one foreign zone, "· jeweils Ortszeit" with
    /// several zones; the number of blocks on the right.
    private func header(_ rows: [TimelineRow]) -> some View {
        let blocks = rows.compactMap { row -> TimelineBlock? in if case .block(let block) = row { block } else { nil } }
        let zones = Set(blocks.flatMap { [$0.startZone.identifier, $0.endZone.identifier] })
        let title: String
        if zones.count > 1 {
            title = String(localized: "Zeitleiste · jeweils Ortszeit")
        } else if let zone = blocks.first?.startZone, zone.identifier != store.homeZone.identifier {
            title = String(localized: "Zeitleiste · Ortszeit \(ZoneText.short(zone, at: blocks[0].start))")
        } else {
            title = String(localized: "Zeitleiste")
        }
        return HStack {
            Text(title)
            Spacer()
            if !blocks.isEmpty {
                Text(blocks.count == 1 ? String(localized: "1 Block") : String(localized: "\(blocks.count) Blöcke"))
            }
        }
    }

    private func blockRow(_ block: TimelineBlock) -> some View {
        let entry = block.entry
        return VStack(alignment: .leading, spacing: 6) {
            Button { edit(entry) } label: {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(block.activity.color).frame(width: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.timeText).font(.subheadline.monospacedDigit())
                        Text(subtitle(block)).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(2)
                    }
                    Spacer()
                    if let net = block.netSeconds {
                        Text(StatementFormat.hours(net)).font(.subheadline.monospacedDigit())
                    } else {
                        Text("Ende fehlt").font(.caption).foregroundStyle(Theme.weekend)
                    }
                }
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("block-\(entry.id.uuidString)")
            if block.activity == .travel { travelToggle(entry) }
            ForEach(Array((entry.details?.breaks ?? []).sorted { $0.startSeconds < $1.startSeconds }.enumerated()),
                    id: \.offset) { _, pause in
                breakRow(pause)
            }
            if entry.details?.breaks == nil, entry.breakSeconds > 0 {
                indented(Text("Pause \(StatementFormat.hours(entry.breakSeconds)) ohne Uhrzeit"))
            }
            ForEach(Array((entry.details?.gaps ?? []).enumerated()), id: \.offset) { index, gap in
                stayGapRow(gap, entryID: entry.id, index: index)
            }
            // A template proposal (swipe "Arbeit") has no doubt to show but still waits for "Passt so".
            if entry.isUnconfirmedAutomatic, let origin = entry.origin, !origin.uncertain.isEmpty || origin.source == .template,
               entry.endSeconds != nil {
                Button {
                    update(entry.id) { $0.confirm(keepProvenance: true) }
                } label: {
                    Label("Passt so", systemImage: "checkmark.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("confirmEntry")
            }
        }
        .swipeActions { deleteButton(entry.id) }
    }

    private func subtitle(_ block: TimelineBlock) -> String {
        let entry = block.entry
        var parts = [block.activity.localizedName]
        if block.activity == .meal { parts[0] += " · " + String(localized: "zählt als Arbeit") }
        if let place = entry.details?.place, !place.isEmpty { parts.append(place) }
        if !entry.note.isEmpty { parts.append(entry.note) }
        if let category = store.category(entry.categoryID) { parts.append(category.name) }
        return parts.joined(separator: " · ")
    }

    private func breakRow(_ pause: BreakInterval) -> some View {
        indented(HStack {
            Text("Pause \(HoursFormat.clock(pause.startSeconds))–\(HoursFormat.clock(pause.endSeconds))")
            if pause.isAutomatic && !pause.confirmed {
                Text("automatisch").foregroundStyle(Theme.weekend)
            }
            Spacer()
            Text(StatementFormat.hours(pause.seconds)).monospacedDigit()
        })
    }

    /// "Zählt als Arbeitszeit (ArbZG)" right in a travel block, with how the travel is credited.
    private func travelToggle(_ entry: TimeEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Zählt als Arbeitszeit (ArbZG)", isOn: Binding(
                get: { entry.details?.countsAsLegalWork == true },
                set: { value in update(entry.id) { $0.details?.countsAsLegalWork = value } }))
                .font(.footnote)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("inlineLegalWork-\(entry.id.uuidString)")
            Text(travelCreditNote(entry)).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .padding(.leading, 14)
    }

    private func travelCreditNote(_ entry: TimeEntry) -> String {
        if entry.details?.countsAsLegalWork == true {
            return String(localized: "Zählt als Arbeitszeit und wird wie Arbeit gutgeschrieben.")
        }
        let governed = store.settings.compliance?.governsAccount(record.date) == true
        let rule = governed ? (store.settings.compliance?.version(on: record.date)?.rules.travelCredit ?? .full) : .full
        switch rule {
        case .full: return String(localized: "Wird 1:1 gutgeschrieben, ohne Kappung.")
        case .percent(let percent): return String(localized: "Wird zu \(percent) Prozent gutgeschrieben.")
        case .cappedPerDay(let seconds): return String(localized: "Wird bis \(Hours.text(seconds)) am Tag gutgeschrieben.")
        case .none: return String(localized: "Wird nicht gutgeschrieben.")
        }
    }

    /// Free time between two blocks. From 15 minutes on it counts as a break (§ 4) unless marked
    /// "keine Pause"; shorter gaps never count. A marked gap says what it counts as.
    private func gapRow(_ start: Date, _ end: Date) -> some View {
        let gap = DateInterval(start: start, end: end)
        // In the local time of the blocks around it, like the blocks themselves.
        let times = record.gapText(gap, homeZone: store.homeZone)
        let long = gap.duration >= TimelineRow.minimumBreak
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Lücke \(times)").lineLimit(1).fixedSize()
                Spacer()
                if !long { Text("keine Pause") }
                Text(StatementFormat.hours(Int(gap.duration))).monospacedDigit()
            }
            if long {
                HStack(spacing: 8) {
                    ForEach([false, true], id: \.self) { notBreak in
                        let chosen = record.isNotBreak(gap) == notBreak
                        Button(notBreak ? String(localized: "keine Pause") : String(localized: "Pause")) {
                            record.setNotBreak(gap, notBreak)
                        }
                        .buttonStyle(.bordered)
                        .tint(chosen ? Theme.accent : .gray)
                        .lineLimit(1)
                        .fixedSize()
                        .accessibilityIdentifier(notBreak ? "gapNotBreak" : "gapIsBreak")
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                    if let activity = record.markedGapActivity(gap, homeZone: store.homeZone) {
                        Text(activity == .travel ? String(localized: "zählt als Reise") : String(localized: "zählt als Arbeitszeit"))
                            .accessibilityIdentifier("gapCountsAs")
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.secondaryText)
        .padding(.leading, 14)
    }

    /// An absence between two stays of a location entry: unanswered it counts as work.
    private func stayGapRow(_ gap: StayGap, entryID: UUID, index: Int) -> some View {
        indented(HStack(spacing: 8) {
            Text("Lücke \(HoursFormat.clock(gap.startSeconds))–\(HoursFormat.clock(gap.endSeconds))")
            Spacer()
            ForEach([GapAnswer.work, .pause], id: \.self) { answer in
                let chosen = gap.answer == answer
                Button(answer == .work ? String(localized: "Arbeit") : String(localized: "Pause")) {
                    update(entryID) { $0.details?.gaps?[index].answer = answer }
                }
                .buttonStyle(.bordered)
                .tint(chosen ? Theme.accent : .gray)
                .accessibilityIdentifier(answer == .work ? "gapWork" : "gapPause")
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        })
    }

    private func otherRow(_ entry: TimeEntry) -> some View {
        EntrySummary(entry: entry, documented: true)
    }

    private func indented<Content: View>(_ content: Content) -> some View {
        content.font(.caption).foregroundStyle(Theme.secondaryText).padding(.leading, 14)
    }

    private func deleteButton(_ id: UUID) -> some View {
        Button(role: .destructive) {
            record.entries.removeAll { $0.id == id }
        } label: {
            Label("Löschen", systemImage: "trash")
        }
    }

    private func update(_ id: UUID, _ change: (inout TimeEntry) -> Void) {
        guard let index = record.entries.firstIndex(where: { $0.id == id }) else { return }
        change(&record.entries[index])
    }
}
