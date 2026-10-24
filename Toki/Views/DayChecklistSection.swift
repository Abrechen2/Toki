import SwiftUI
import TokiCore

/// "Prüfung ArbZG" of a documented day: the checks it passed (green ticks) and the hints (grey "i").
/// Problems stay in the findings card above.
struct DayChecklistSection: View {
    @Environment(AppStore.self) private var store
    let passed: [DayCheckItem]
    let hints: [Finding]
    let legalWorkSeconds: Int

    var body: some View {
        if !passed.isEmpty || !hints.isEmpty {
            Section("Prüfung ArbZG") {
                ForEach(passed, id: \.self) { item in
                    row(Text("✓").foregroundStyle(Theme.positiveText), Text(Self.text(item, zone: zone(of: item))))
                }
                ForEach(hints, id: \.self) { finding in
                    row(Text("i").foregroundStyle(Theme.secondaryText),
                        Text(finding.code.localizedTitle(finding, legalWorkSeconds: legalWorkSeconds))
                            .foregroundStyle(.primary.opacity(0.85)))
                }
            }
            .accessibilityIdentifier("dayChecklist")
        }
    }

    /// The next work start is named in the local time of its block ("bis Do 08:00" in Dubai).
    private func zone(of item: DayCheckItem) -> TimeZone {
        guard case .restUntilNext(let rest) = item else { return store.homeZone }
        let blocks = store.day(rest.nextDate).entries
            .compactMap { TimelineBlock(entry: $0, on: rest.nextDate, home: store.homeZone) }
        return blocks.first { abs($0.start.timeIntervalSince(rest.nextStart)) < 1 }?.startZone ?? store.homeZone
    }

    private func row(_ mark: some View, _ text: some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            mark.font(.subheadline.bold()).frame(width: 12).accessibilityHidden(true)
            text.font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    static func text(_ item: DayCheckItem, zone: TimeZone) -> String {
        switch item {
        case .shortBlocks(let work):
            return String(localized: "Arbeitszeit \(Hours.text(work)), Blöcke unter 6 h")
        case .breaksSufficient(let work, let breaks):
            return String(localized: "Arbeitszeit \(Hours.text(work)), Pausen \(Hours.text(breaks)) ausreichend")
        case .restUntilNext(let rest):
            return String(localized: "Ruhezeit bis \(RestText.next(rest, zone: zone)): \(Hours.text(rest.seconds))")
        }
    }
}

enum RestText {
    /// "Do 08:00": weekday and time of the next work start in the home zone.
    static func next(_ rest: RestAfter, zone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
        style.timeZone = zone
        return rest.nextStart.formatted(style)
    }

    /// Line under the timeline: "Ruhezeit bis zum nächsten Arbeitsbeginn: 12:30 h."
    static func footer(_ rest: RestAfter) -> String {
        rest.isEnough
            ? String(localized: "Ruhezeit bis zum nächsten Arbeitsbeginn: \(Hours.text(rest.seconds)).")
            : String(localized: "Ruhezeit bis zum nächsten Arbeitsbeginn: \(Hours.text(rest.seconds)) – unter 11 h.")
    }
}
