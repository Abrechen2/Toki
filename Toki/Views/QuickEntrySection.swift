import SwiftUI
import TokiCore

/// Quick entry of an empty day, with and without the documentation mode: up to N preset buttons
/// (the office day highlighted), typed times with a live ArbZG check in the mode, and one row for
/// the other day types (vacation, compensation day, sick, replacement rest day …).
struct QuickEntrySection: View {
    @Environment(AppStore.self) private var store
    let date: LocalDate
    let documented: Bool
    /// Adds the preset's entries to the open day; the title names it in the banner.
    let apply: (WorkPreset, PresetSource?, String) -> Void
    /// Books a whole-day type and closes the editor.
    let bookDayType: (EntryKind) -> Void
    let chooseRest: () -> Void

    @State private var start = 8 * 3600 + 1800
    @State private var end = 16 * 3600 + 1800
    @State private var pause = 0
    @State private var category = TimeEntry(kind: .work)
    @State private var loaded = false

    var body: some View {
        let suggestions = store.presetSuggestions(for: date)
        let violations = Dictionary(uniqueKeysWithValues: suggestions.map {
            ($0.source, documented ? store.presetViolations($0.preset, on: date) : [])
        })
        if !suggestions.isEmpty {
            Section {
                VStack(spacing: 8) {
                    ForEach(suggestions, id: \.source) { suggestion in
                        presetButton(suggestion, violations: violations[suggestion.source] ?? [])
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                // A preset that would break § 4 points to where the break is set; no break is invented.
                if violations.values.contains(where: { $0.contains(.breakTotal) || $0.contains(.continuousWork) }) {
                    NavigationLink { SettingsView() } label: {
                        Label("Pause im Wochenplan oder automatische Pause einstellen", systemImage: "cup.and.saucer")
                            .font(.footnote)
                            .foregroundStyle(Theme.warningText)
                    }
                    .accessibilityIdentifier("presetBreakHint")
                }
            } header: {
                Text("Schnell eintragen")
            }
        }
        timesSection(header: suggestions.isEmpty ? "Schnell eintragen" : "Oder Zeiten eingeben")
            .onAppear(perform: load)
        otherDayTypeSection
    }

    // MARK: Presets

    private func presetButton(_ suggestion: PresetSuggestion, violations: Set<FindingCode>) -> some View {
        let preset = suggestion.preset
        let isDefault = suggestion.source == .office
        let title = PresetText.title(suggestion.source, preset: preset)
        let entries = store.applying(preset, to: DayRecord(date: date, targetSeconds: 0, entries: [])).entries
        let isOwn = suggestion.source != .office && !isLastDay(suggestion.source)
        return Button { apply(preset, suggestion.source, title) } label: {
            HStack(spacing: 12) {
                Image(systemName: PresetText.symbol(suggestion.source, preset: preset))
                    .font(.title3)
                    .foregroundStyle(isDefault ? Theme.accent : Theme.secondaryText)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    let detail = PresetText.detail(preset, entries: entries, clock: documented, ownHint: isOwn)
                    let violation = PresetText.violation(violations)
                    Text(violation.map { "\(detail) · \($0)" } ?? detail)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(violation != nil ? Theme.warningText
                                         : (isDefault ? Theme.accent.opacity(0.85) : Theme.secondaryText))
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Hours.plain(preset.workSeconds, clock: documented))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                    if isDefault {
                        Text("Wochenplan").font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(isDefault ? Theme.selectedFill : Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay { if isDefault { RoundedRectangle(cornerRadius: 16).stroke(Theme.accent, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(PresetText.identifier(suggestion.source, preset: preset))
    }

    private func isLastDay(_ source: PresetSource) -> Bool {
        if case .lastDay = source { return true }
        return false
    }

    // MARK: Typed times

    private func timesSection(header: LocalizedStringKey) -> some View {
        let check = Presets.check(start: start, end: end, breakSeconds: pause)
        return Section {
            HStack(alignment: .top, spacing: 8) {
                field("Beginn") {
                    DatePicker("Beginn", selection: TimeOfDay.binding($start, on: date), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .accessibilityIdentifier("quickStart")
                }
                field("Ende") {
                    DatePicker("Ende", selection: TimeOfDay.binding($end, on: date), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .accessibilityIdentifier("quickEnd")
                }
                field("Pause") {
                    Picker("Pause", selection: $pause) {
                        ForEach(Set([0, 15, 30, 45, 60, 90, pause / 60]).sorted(), id: \.self) { minutes in
                            Text(minutes == 0 ? String(localized: "keine") : Hours.plain(minutes * 60, clock: documented))
                                .tag(minutes * 60)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("quickBreak")
                }
            }
            if !store.settings.categories.isEmpty {
                CategoryPicker(entry: $category)
            }
            HStack(spacing: 10) {
                if documented { checkLine(check) }
                Spacer(minLength: 0)
                Button {
                    let block = PresetBlock(startSeconds: start, endSeconds: end, breakSeconds: pause,
                                            categoryID: category.categoryID)
                    apply(WorkPreset(name: "", blocks: [block]), nil, String(localized: "Arbeitstag"))
                } label: {
                    Text("Eintragen").font(.subheadline.weight(.semibold)).padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("quickWorkday")
            }
        } header: {
            Text(header)
        }
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(Theme.secondaryText)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "✓ 8:15 h · Pause reicht", or the first statutory problem of the typed times.
    private func checkLine(_ check: QuickCheck) -> some View {
        let text: String
        let color: Color
        switch check.problem {
        case nil:
            text = pause > 0 ? String(localized: "✓ \(Hours.text(check.workSeconds)) · Pause reicht")
                : String(localized: "✓ \(Hours.text(check.workSeconds))")
            color = Theme.positiveText
        case .overTenHours:
            text = String(localized: "\(Hours.text(check.workSeconds)) – über 10 h (§ 3)")
            color = Theme.negativeText
        case .breakTooShort(let required):
            text = String(localized: "Pause zu kurz – mindestens \(required / 60) min (§ 4)")
            color = Theme.negativeText
        }
        return Text(text).font(.footnote.monospacedDigit()).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("quickCheck")
    }

    // MARK: Other day types

    /// Kinds offered under "Andere Tagesart"; the first four name the row.
    private var dayTypes: [EntryKind] {
        documented ? [.vacation, .overtimeReduction, .sick, .replacementRest, .childSick, .publicHoliday, .specialLeave]
            : [.vacation, .sick, .publicHoliday, .overtimeReduction, .childSick, .specialLeave]
    }

    private var otherDayTypeSection: some View {
        let names = dayTypes.prefix(4).map { $0.name(documented: documented) }.joined(separator: ", ")
        return Section {
            Menu {
                ForEach(dayTypes, id: \.self) { kind in
                    Button {
                        if kind == .replacementRest { chooseRest() } else { bookDayType(kind) }
                    } label: {
                        Label(kind.name(documented: documented), systemImage: kind.symbol)
                    }
                    .accessibilityIdentifier("dayType-\(kind.rawValue)")
                }
            } label: {
                HStack {
                    Text("Andere Tagesart: \(names)").font(.subheadline).foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("otherDayType")
        } footer: {
            if documented {
                Text("Ein Tipp trägt den Tag ein. Weicht er ab, danach im Block anpassen. Nach dem Folgetag eingetragen = „nachgetragen“.")
            } else {
                Text("Ein Tipp trägt den Tag ein. Weicht er ab, danach anpassen.")
            }
        }
    }

    /// Typed times start from the schedule of the day's weekday.
    private func load() {
        guard !loaded else { return }
        loaded = true
        let template = store.settings.schedule(on: date).workEntry(for: date)
        start = template.startSeconds ?? start
        end = template.endSeconds ?? end
        pause = template.breakSeconds
    }
}
