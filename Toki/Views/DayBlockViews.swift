import SwiftUI
import TokiCore

extension BlockKind {
    var localizedName: String {
        switch self {
        case .trip: return String(localized: "Dienstreise")
        case .vacation: return EntryKind.vacation.localizedName
        case .sick: return EntryKind.sick.localizedName
        case .childSick: return EntryKind.childSick.localizedName
        case .publicHoliday: return EntryKind.publicHoliday.localizedName
        }
    }

    var color: Color {
        switch self {
        case .trip: return Theme.travel
        case .vacation: return Theme.accent
        case .sick, .childSick: return Theme.weekend
        case .publicHoliday: return Theme.secondaryText
        }
    }

    var captionColor: Color {
        switch self {
        case .trip: return Theme.travelText
        case .vacation: return Theme.accent
        case .sick, .childSick: return Theme.warningText
        case .publicHoliday: return Theme.secondaryText
        }
    }
}

extension DayBlock {
    /// "Dienstreise · Hamburg · 2 Tage · 1 Übernachtung"; only trips name their nights.
    var caption: String {
        var parts = [kind.localizedName]
        if let note, !note.isEmpty { parts.append(note) }
        if crossesMonths, let dates {
            parts.append("\(DateText.dayMonth(dates.lowerBound))–\(DateText.dayMonth(dates.upperBound))")
        }
        parts.append(calendarDays == 1 ? String(localized: "1 Tag") : String(localized: "\(calendarDays) Tage"))
        if kind == .trip {
            switch nights {
            case 0: parts.append(String(localized: "ohne Übernachtung"))
            case 1: parts.append(String(localized: "1 Übernachtung"))
            default: parts.append(String(localized: "\(nights) Übernachtungen"))
            }
        } else if workingDays != calendarDays {
            parts.append(String(localized: "\(workingDays) Arbeitstage"))
        }
        return parts.joined(separator: " · ")
    }
}

/// The vertical bar left of a block's rows; capped at the first and last row.
struct BlockBar: View {
    let block: DayBlock
    let position: DayBlock.Position

    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: round(top), bottomLeadingRadius: round(bottom),
                               bottomTrailingRadius: round(bottom), topTrailingRadius: round(top))
            .fill(block.kind.color)
            .frame(width: 4)
            .accessibilityHidden(true)
    }

    private var top: Bool { position == .start || position == .single }
    private var bottom: Bool { position == .end || position == .single }
    private func round(_ capped: Bool) -> CGFloat { capped ? 2 : 0 }
}

/// Mehr → Zusammenhängende Tage: which days form a block and how it is drawn.
struct BlocksSettingsView: View {
    @Environment(AppStore.self) private var store

    private static let minimums = [1, 2, 3, 5]
    private static let pickable: [BlockKind] = [.trip, .vacation, .sick, .childSick, .publicHoliday]

    private var blocks: BlockSettings { store.settings.blocks }

    private func change(_ edit: (inout BlockSettings) -> Void) {
        var new = store.settings
        edit(&new.blocks)
        store.saveSettings(new)
    }

    var body: some View {
        List {
            Section {
                Toggle("Bemerkung statt Pause", isOn: Binding(
                    get: { store.settings.listRemarkInsteadOfBreak },
                    set: { value in var new = store.settings; new.listRemarkInsteadOfBreak = value; store.saveSettings(new) }))
                    .accessibilityIdentifier("remarkInsteadOfBreak")
            } header: {
                Text("Monatsliste")
            } footer: {
                Text("Zeigt in der Zeile eines Tages die Bemerkung neben den Zeiten, ohne Bemerkung den Ort. Die Pause steht dann nicht mehr dabei.")
            }
            Section {
                Toggle("Zusammenhängende Tage hervorheben", isOn: Binding(
                    get: { blocks.isEnabled }, set: { value in change { $0.isEnabled = value } }))
                    .accessibilityIdentifier("blocksEnabled")
            } footer: {
                Text("Aufeinanderfolgende Tage mit Dienstreise, Urlaub oder Krankheit zeigen Monatsliste und PDF als ein Block. Eine Dienstreise markierst du im Tag über den Schalter „Dienstreise“.")
            }
            if blocks.isEnabled {
                Section("Welche Tage") {
                    ForEach(Self.pickable, id: \.self) { kind in
                        Toggle(isOn: Binding(
                            get: { blocks.kinds.contains(kind) },
                            set: { on in change { if on { $0.kinds.insert(kind) } else { $0.kinds.remove(kind) } } })) {
                            Label { Text(kind.localizedName) } icon: {
                                Circle().fill(kind.color).frame(width: 10, height: 10)
                            }
                        }
                    }
                }
                Section {
                    Toggle("Wochenenden überbrücken", isOn: Binding(
                        get: { blocks.bridgeNonWorking }, set: { value in change { $0.bridgeNonWorking = value } }))
                    Picker("Ab", selection: Binding(
                        get: { blocks.minimumDays }, set: { value in change { $0.minimumDays = value } })) {
                        ForEach(Self.minimums, id: \.self) { days in
                            Text(days == 1 ? String(localized: "1 Tag") : String(localized: "\(days) Tage")).tag(days)
                        }
                    }
                } footer: {
                    Text("Bei „2 Tage“ erscheinen Dienstreisen nur mit mindestens einer Übernachtung als Block. Freitag und Montag Urlaub bilden einen Block, das Wochenende dazwischen zählt mit.")
                }
                Section("Darstellung") {
                    Toggle("Beschriftung am ersten Tag", isOn: Binding(
                        get: { blocks.showsCaption }, set: { value in change { $0.showsCaption = value } }))
                    Toggle("Zeilen hinterlegen", isOn: Binding(
                        get: { blocks.showsBand }, set: { value in change { $0.showsBand = value } }))
                }
            }
        }
        .navigationTitle("Zusammenhängende Tage")
        .navigationBarTitleDisplayMode(.inline)
    }
}
