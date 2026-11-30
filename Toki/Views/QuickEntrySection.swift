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
    /// Opens the entry sheet for times, other kinds and day types.
    let openEntry: () -> Void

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
        Section {
            Button(action: openEntry) {
                Label("Zeiten eintragen oder andere Art wählen", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("quickEnterTimes")
        } header: {
            if suggestions.isEmpty { Text("Schnell eintragen") }
        }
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
}
