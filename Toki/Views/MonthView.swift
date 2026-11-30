import SwiftUI
import TokiCore

struct DaySelection: Identifiable {
    let date: LocalDate
    var id: String { date.iso }
}

struct MonthView: View {
    @Environment(AppStore.self) private var store
    @State private var month = LocalDate.today().firstOfMonth
    @State private var selection: DaySelection?
    @State private var showQuickVacation = false
    /// Selection mode: empty days are ticked and booked together (artboard 8c).
    @State private var selecting = false
    @State private var selected: Set<LocalDate> = []
    /// ArbZG findings per month with the store revision they were computed for; a month is
    /// checked again only after a saved change, and off the main actor.
    @State private var findingsCache: [LocalDate: (revision: Int, findings: [LocalDate: [Finding]])] = [:]

    private var findings: [LocalDate: [Finding]] { findingsCache[month]?.findings ?? [:] }

    /// Blocks of consecutive trip, vacation and sick days; bridged days are weekends and holidays. The
    /// neighbouring months are part of the search, so a trip over a month change is one block.
    private func blocks(for days: [DayRecord]) -> [DayBlock] {
        let settings = store.settings
        let span = store.days(in: month.addingMonths(-1)) + days + store.days(in: month.addingMonths(1))
        var holidays: [LocalDate: String] = [:]
        for year in Set(span.map(\.date.year)) {
            holidays.merge(Holidays.dates(year: year, region: settings.holidayRegion, options: settings.holidayOptions)) { a, _ in a }
        }
        return DayBlock.blocks(in: span, settings: settings.blocks, isHoliday: { holidays[$0] != nil })
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    let monthDays = store.days(in: month)
                    let monthBlocks = blocks(for: monthDays)
                    ForEach(monthDays) { day in
                        let block = monthBlocks.first { $0.position(of: day.date) != nil }
                        let selectable = isSelectable(day)
                        Button {
                            if !selecting {
                                selection = DaySelection(date: day.date)
                            } else if selected.contains(day.date) {
                                selected.remove(day.date)
                            } else {
                                selected.insert(day.date)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                if selecting { SelectionMark(selectable: selectable, selected: selected.contains(day.date)) }
                                DayRow(day: day, findings: (findings[day.date] ?? []).filter { !$0.code.isReviewedAtMonthClose }, block: block)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(block == nil ? nil : EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 16))
                        .listRowBackground(block != nil && store.settings.blocks.showsBand ? block?.kind.color.opacity(0.12) : nil)
                        .disabled(selecting && !selectable)
                        .opacity(selecting && !selectable ? 0.55 : 1)
                        .accessibilityIdentifier("day-\(day.date.iso)")
                        .accessibilityAddTraits(selected.contains(day.date) ? .isSelected : [])
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if !selecting && day.entries.isEmpty {
                                Button { store.addStandardWorkday(day.date) } label: {
                                    Label("Arbeit", systemImage: "clock.fill")
                                }
                                .tint(Theme.positive)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if selecting {
                                EmptyView()
                            } else if day.entries.isEmpty {
                                Button { store.addDayType(.vacation, on: day.date) } label: {
                                    Label("Urlaub", systemImage: "beach.umbrella")
                                }
                                .tint(Theme.accent)
                            } else {
                                Button("Leeren", role: .destructive) {
                                    var cleared = day
                                    cleared.entries = []
                                    store.save(cleared)
                                }
                            }
                        }
                        .id(day.date.iso)
                        .listRowBackground(selected.contains(day.date) ? Theme.selectedFill
                                           : (day.date == .today() ? Theme.accent.opacity(0.15) : Theme.card))
                    }
                }
                .listStyle(.plain)
                .onAppear { proxy.scrollTo(LocalDate.today().iso, anchor: .center) }
            }
            // Documentation mode only: stamping card above the list; nothing otherwise.
            .safeAreaInset(edge: .top) {
                if selecting {
                    Text("Leere Tage antippen, dann einmal eintragen.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .background(.bar)
                } else if store.settings.compliance?.documents(.today()) == true {
                    StampCard()
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting {
                    DaySelectionBar(dates: selected.sorted()) { result in
                        if let result {
                            store.showToast(result.count == 1 ? String(localized: "1 Tag eingetragen")
                                            : String(localized: "\(result.count) Tage eingetragen"), undo: result.undo)
                        }
                        endSelection()
                    }
                } else {
                    MonthSummaryCard(month: month)
                }
            }
            .task(id: FindingsKey(month: month, revision: store.revision)) { await refreshFindings() }
            .navigationTitle(DateText.monthYear(month))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The month stays visible with the mode on: the badge sits next to it (or under
                // it) instead of pushing the title out of the toolbar.
                ToolbarItem(placement: .principal) {
                    MonthTitle(text: DateText.monthYear(month), badge: store.settings.compliance?.isOn == true)
                }
                if selecting {
                    // The selection is kept across months, so a gap over a month end is one booking.
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Fertig") { endSelection() }.accessibilityIdentifier("endSelection")
                        Button { month = month.addingMonths(-1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Vorheriger Monat")
                        Button { month = month.addingMonths(1) } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel("Nächster Monat")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Alle leeren") { selectAllEmpty() }.accessibilityIdentifier("selectAllEmpty")
                    }
                } else {
                    navigationButtons
                }
            }
            .sheet(item: $selection) { DayEditorView(date: $0.date) }
            .sheet(isPresented: $showQuickVacation) { QuickVacationView(start: month == LocalDate.today().firstOfMonth ? .today() : month) }
        }
    }

    @ToolbarContentBuilder private var navigationButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button { month = month.addingMonths(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Vorheriger Monat")
            Button { month = month.addingMonths(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Nächster Monat")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Heute") { month = LocalDate.today().firstOfMonth }
            Menu {
                Button { selection = DaySelection(date: .today()) } label: {
                    Label("Eintrag für heute", systemImage: "clock")
                }
                Button { showQuickVacation = true } label: {
                    Label("Urlaub eintragen", systemImage: "beach.umbrella")
                }
                Button { selecting = true } label: {
                    Label("Auswählen", systemImage: "checklist")
                }
                .accessibilityIdentifier("startSelection")
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Hinzufügen")
        }
    }

    /// Only past empty days with a target can be booked together (work cannot be confirmed in
    /// advance): the schedule's target, and no public holiday (the same rule as the office preset).
    private func isSelectable(_ day: DayRecord) -> Bool {
        day.entries.isEmpty && day.targetSeconds > 0 && day.date < .today()
            && Presets.holidayName(on: day.date, settings: store.settings) == nil
    }

    /// "Alle leeren": adds every selectable day of the month (the empty ones up to yesterday); days
    /// ticked in other months stay.
    private func selectAllEmpty() {
        selected.formUnion(store.days(in: month).filter(isSelectable).map(\.date))
    }

    private func endSelection() {
        selecting = false
        selected = []
    }

    private func refreshFindings() async {
        let month = self.month, revision = store.revision
        guard findingsCache[month]?.revision != revision else { return }
        guard store.settings.compliance != nil else {
            findingsCache[month] = (revision, [:])
            return
        }
        let days = store.days, settings = store.settings
        let found = await Task.detached(priority: .userInitiated) {
            AppStore.findings(in: month.firstOfMonth...month.lastOfMonth, days: days, settings: settings, now: Date())
        }.value
        guard !Task.isCancelled else { return }
        // Results of other revisions are stale; keep only this one.
        findingsCache = findingsCache.filter { $0.value.revision == revision }
        findingsCache[month] = (revision, found)
    }
}

/// Circle in front of a row in the selection mode: filled when chosen, empty when selectable.
private struct SelectionMark: View {
    let selectable: Bool
    let selected: Bool

    var body: some View {
        ZStack {
            if selected {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
            } else if selectable {
                Circle().stroke(Color(white: 0.28), lineWidth: 2)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

/// "Mai 2027", with the green "ArbZG" badge next to it while the documentation mode is on. When
/// the toolbar buttons leave too little room (long month names), the badge moves under the name in
/// a smaller size, so the month is never cut off.
private struct MonthTitle: View {
    let text: String
    let badge: Bool

    var body: some View {
        if badge {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    title
                    ArbZGBadge(compact: false)
                }
                VStack(spacing: 1) {
                    title
                    ArbZGBadge(compact: true)
                }
            }
        } else {
            title
        }
    }

    private var title: some View {
        Text(text)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityIdentifier("monthTitle")
    }
}

/// Green "ArbZG" label in the header while the documentation mode is on.
private struct ArbZGBadge: View {
    let compact: Bool

    var body: some View {
        Label("ArbZG", systemImage: "shield")
            .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(Theme.positiveText)
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 1 : 4)
            .background(Theme.positiveBackground, in: Capsule())
            .fixedSize()
            .accessibilityLabel("Nachweis nach ArbZG an")
            .accessibilityIdentifier("arbzgBadge")
    }
}

private struct FindingsKey: Hashable {
    let month: LocalDate
    let revision: Int
}

struct DayRow: View {
    @Environment(AppStore.self) private var store
    let day: DayRecord
    /// ArbZG findings of the day; empty outside the documentation mode.
    var findings: [Finding] = []
    /// The block this day belongs to; the row then draws the bar and, on the first day, the caption.
    var block: DayBlock? = nil

    private var isStored: Bool { store.days[day.date] != nil }
    /// A governed past workday without an entry: counted −target, so the row shows it next to the
    /// "Kein Eintrag" badge.
    private var missingDebit: Int? { store.missingDebit(day) }

    private var documented: Bool { store.settings.compliance?.documents(day.date) == true }
    private var isMissing: Bool { day.entries.isEmpty && findings.contains { $0.code == .missingRecord } }

    var body: some View {
        if let block, let position = block.position(of: day.date) {
            HStack(spacing: 4) {
                BlockBar(block: block, position: position)
                content.padding(.vertical, 11)
            }
        } else {
            content
        }
    }

    /// The first row of a month for a block that began in the month before: the caption stands there.
    private func continuesFromLastMonth(_ block: DayBlock) -> Bool {
        day.date == day.date.firstOfMonth && (block.dates?.lowerBound ?? day.date) < day.date
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(DateText.weekdayShort(day.date))
                    .font(.caption.bold())
                    .foregroundStyle(day.date.isWeekend ? Theme.weekend : Theme.secondaryText)
                Text(DateText.dayMonth(day.date)).font(.subheadline.monospacedDigit())
            }
            .frame(width: 52, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                if let block, store.settings.blocks.showsCaption, let position = block.position(of: day.date),
                   position == .start || position == .single || continuesFromLastMonth(block) {
                    Text(block.caption)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(block.kind.captionColor)
                        .accessibilityIdentifier("blockCaption-\(day.date.iso)")
                }
                if isMissing {
                    Text("Kein Eintrag").foregroundStyle(Theme.negativeText)
                    Text("Arbeitstag ohne Erfassung – nachtragen").font(.caption).foregroundStyle(Theme.secondaryText)
                } else if day.entries.isEmpty {
                    Text(day.credit == nil ? "–" : "Kein Eintrag").foregroundStyle(Theme.secondaryText)
                }
                ForEach(day.entries) { entry in
                    EntrySummary(entry: entry, documented: documented, date: day.date,
                                 remarkInsteadOfBreak: store.settings.listRemarkInsteadOfBreak)
                }
                if let credit = day.credit {
                    let text = credit.note.isEmpty ? String(localized: "Urlaubstag-Gutschrift") : credit.note
                    Label(credit.days == 1 ? text : "+\(HoursFormat.days(credit.days)) · \(text)", systemImage: "plus.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.positiveText)
                }
                if let correction = day.vacationCorrection {
                    Label("Urlaubskonto \(correction.days > 0 ? "+" : "")\(HoursFormat.days(correction.days))"
                          + (correction.note.isEmpty ? "" : " · \(correction.note)"),
                          systemImage: "plusminus.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                }
                if !findings.isEmpty { FindingBadges(date: day.date, day: day, findings: findings) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            let account = store.account(day)
            let overtime = account.deltaSeconds
            if let missingDebit {
                Text(Hours.signed(missingDebit, clock: documented))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.overtimeColor(missingDebit))
            } else if isStored && (account.creditSeconds > 0 || overtime != 0) {
                let hours = ActualHours([account])
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Hours.plain(hours.actualSeconds, clock: documented)).font(.subheadline.monospacedDigit())
                    if let legalWork = hours.legalWorkCaptionSeconds {
                        Text("ArbZG \(Hours.plain(legalWork, clock: documented))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Text(Hours.signed(overtime, clock: documented))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.overtimeColor(overtime))
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct MonthSummaryCard: View {
    @Environment(AppStore.self) private var store
    let month: LocalDate
    /// Legal work per Werktag over the last 24 weeks (or the documented part), while the
    /// documentation mode is on.
    @State private var average: AverageSpan?

    var body: some View {
        let days = store.days(in: month)
        let monthOvertime = store.overtimeSum(days)
        let today = LocalDate.today()
        // With the mode on, hours show as clock values and the account sits next to the
        // 24-week average (the vacation balance stays in the Urlaub tab).
        let mode = store.settings.compliance?.isOn == true
        VStack(spacing: 8) {
            HStack {
                StatTile(hours: store.actualHours(days), title: "Ist Monat", clock: mode)
                StatTile(title: "Überstunden Monat", value: Hours.signed(monthOvertime, clock: mode),
                         color: Theme.overtimeColor(monthOvertime))
            }
            HStack {
                if mode {
                    StatTile(title: "Zeitkonto", value: StatementFormat.signed(store.overtimeTotal),
                             color: Theme.overtimeColor(store.overtimeTotal))
                    StatTile(title: averageTitle, value: average.map { Hours.text($0.seconds) } ?? "–")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("average24Weeks")
                } else {
                    StatTile(title: "Überstundenkonto", value: HoursFormat.signed(store.overtimeTotal),
                             color: Theme.overtimeColor(store.overtimeTotal))
                    StatTile(title: "Resturlaub heute", value: "\(HoursFormat.days(store.vacationBalance(on: today))) d")
                }
            }
        }
        .task(id: store.revision) { await refreshAverage() }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    /// "Ø 24 Wochen (ArbZG)", or the weeks documented so far ("Ø 8 Wochen (ArbZG)").
    private var averageTitle: LocalizedStringKey {
        let weeks = average?.weeks ?? 24
        return weeks == 1 ? "Ø 1 Woche (ArbZG)" : "Ø \(weeks) Wochen (ArbZG)"
    }

    private func refreshAverage() async {
        guard store.settings.compliance?.isOn == true else { average = nil; return }
        let days = store.days, settings = store.settings
        let found = await Task.detached(priority: .utility) {
            ComplianceCheck.currentAverage(days: days, settings: settings, homeZone: settings.homeZone, now: Date())
        }.value
        guard !Task.isCancelled else { return }
        average = found
    }
}
