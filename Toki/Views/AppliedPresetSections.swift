import SwiftUI
import TokiCore

/// What the quick section booked into the open day: the day before it (for "Rückgängig") and
/// the result including chip shifts. Any other change of the entries ends it.
struct AppliedPreset {
    let source: PresetSource?
    let title: String
    let before: DayRecord
    var result: DayRecord
}

/// Green line after a quick entry: "Bürotag eingetragen" with "Rückgängig" (artboard 8b). When the
/// day breaks the ArbZG it is orange and names the violation ("· Verstoß § 4") instead of a tick.
struct AppliedPresetBanner: View {
    let title: String
    /// "Verstoß § 4" or nil.
    var violation: String? = nil
    let undo: () -> Void

    var body: some View {
        let color = violation == nil ? Theme.positiveText : Theme.warningText
        Section {
            HStack(spacing: 10) {
                Text(violation == nil ? "✓" : "!").font(.subheadline.bold()).foregroundStyle(color).accessibilityHidden(true)
                Text(violation.map { String(localized: "\(title) eingetragen · \($0)") } ?? String(localized: "\(title) eingetragen"))
                    .font(.subheadline)
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("presetBanner")
                Button("Rückgängig", action: undo)
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    .tint(color)
                    .accessibilityIdentifier("presetUndo")
            }
            .listRowBackground(violation == nil ? Theme.positiveBackground : Theme.weekend.opacity(0.22))
        }
    }
}

/// "Ende anpassen": moves the end of the last work block by a quarter, half or whole hour. A step
/// that would end the block before its start or inside a break is disabled.
struct EndAdjustSection: View {
    let record: DayRecord
    let homeZone: TimeZone
    /// The times came from a preset (else from typed times).
    let fromPreset: Bool
    let shift: (DayRecord) -> Void

    private static let steps: [(seconds: Int, label: String, id: String)] = [
        (-900, "−0:15", "endMinus15"), (900, "+0:15", "endPlus15"), (1800, "+0:30", "endPlus30"), (3600, "+1:00", "endPlus60"),
    ]

    var body: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(Self.steps, id: \.seconds) { step in
                    let shifted = Presets.shiftingEnd(of: record, by: step.seconds, homeZone: homeZone)
                    Button {
                        if let shifted { shift(shifted) }
                    } label: {
                        Text(verbatim: step.label).font(.subheadline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .disabled(shifted == nil)
                    .accessibilityIdentifier(step.id)
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
        } header: {
            Text("Ende anpassen")
        } footer: {
            if fromPreset {
                Text("Die Zeiten kommen aus der Vorlage und zählen sofort. Sichern übernimmt sie, ohne extra Bestätigung.")
            } else {
                Text("Die Zeiten zählen sofort. Sichern übernimmt sie, ohne extra Bestätigung.")
            }
        }
    }
}
