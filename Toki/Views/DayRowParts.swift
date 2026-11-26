import SwiftUI
import TokiCore

struct EntrySummary: View {
    @Environment(AppStore.self) private var store
    let entry: TimeEntry
    /// Documented days use the documentation mode's names ("Ausgleichstag").
    var documented = false
    /// The entry's day; on documented days times outside the home zone then show their zones.
    var date: LocalDate? = nil
    /// Month list option: the remark stands next to the times in place of the break.
    var remarkInsteadOfBreak = false

    /// With the option on: the entry's note, else its place, else nothing. The break never shows then.
    private var inlineRemark: String? { remarkInsteadOfBreak ? entry.listRemark : nil }

    /// "12:00 GST–19:30 MESZ" like the statement, nil for times in the home zone.
    private var zonedSpan: String? {
        guard documented, let date else { return nil }
        return StatementTimes.span(of: entry, on: date, homeZone: store.homeZone)
    }

    /// Documented days name the positioned breaks ("Pause 12:10–12:40"), others the total.
    private var breakText: String {
        let breaks = (entry.details?.breaks ?? []).sorted { $0.startSeconds < $1.startSeconds }
        guard documented, !breaks.isEmpty else {
            return String(localized: "Pause \(Hours.plain(entry.breakSeconds, clock: documented))")
        }
        let ranges = breaks.map { "\(HoursFormat.clock($0.startSeconds))–\(HoursFormat.clock($0.endSeconds))" }
        return String(localized: "Pause \(ranges.joined(separator: ", "))")
    }

    var body: some View {
        if entry.kind.hasTimes, let start = entry.startSeconds {
            HStack(spacing: 6) {
                if entry.kind == .appointment {
                    Label(EntryKind.appointment.localizedName, systemImage: EntryKind.appointment.symbol)
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                if entry.isUnconfirmedAutomatic {
                    if entry.origin?.source == .template {
                        Image(systemName: "calendar.badge.clock").font(.caption2).foregroundStyle(Theme.accent)
                            .accessibilityLabel("Vorschlag aus dem Wochenplan")
                    } else {
                        Image(systemName: "location.fill").font(.caption2).foregroundStyle(Theme.accent)
                            .accessibilityLabel("Automatisch per Ort")
                    }
                }
                if let end = entry.endSeconds {
                    Text(zonedSpan ?? "\(HoursFormat.clock(start))–\(HoursFormat.clock(end))")
                        .font(.subheadline.monospacedDigit())
                } else if entry.isRunning {
                    Text("läuft seit \(HoursFormat.clock(start))").font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.positiveText)
                } else {
                    Text("\(HoursFormat.clock(start))–?").font(.subheadline.monospacedDigit())
                }
                if remarkInsteadOfBreak {
                    if let inlineRemark {
                        Text(inlineRemark).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                } else if entry.breakSeconds > 0 {
                    Text(breakText)
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                if let category = store.category(entry.categoryID) {
                    CategoryBadge(category: category)
                }
            }
            if entry.kind == .separateTime {
                Text("\(Hours.plain(entry.durationSeconds, clock: documented)) getrennt")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if entry.isUnconfirmedAutomatic, let reasons = entry.origin?.uncertain, !reasons.isEmpty {
                Label("Unsicher: \(reasons.map(\.localizedName).joined(separator: ", "))",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.weekend)
                    .accessibilityIdentifier("uncertain")
            }
            if !entry.note.isEmpty && !(remarkInsteadOfBreak && inlineRemark == entry.note.trimmingCharacters(in: .whitespacesAndNewlines)) {
                Text(entry.note).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
        } else {
            let kindName = entry.kind.name(documented: documented)
            let name = entry.dayFraction == 0.5 ? "½ \(kindName)" : kindName
            Label(entry.note.isEmpty ? name : "\(name) · \(entry.note)",
                  systemImage: entry.kind.symbol)
                .font(.subheadline)
                .lineLimit(1)
        }
    }
}

/// At most one badge for the most serious finding of a day, plus a grey chip for a late record. A
/// missing record is named in the row itself.
struct FindingBadges: View {
    @Environment(AppStore.self) private var store
    let date: LocalDate
    let day: DayRecord
    let findings: [Finding]

    var body: some View {
        HStack(spacing: 6) {
            if let violation = findings.first(where: { $0.severity == .violation }) {
                badge(FindingBadge(text: violation.code.shortLabel, severity: .violation))
                // Next to the late tag the detail would push the badge onto two lines.
                if violation.code == .breakTotal && !findings.contains(where: { $0.code == .lateEntry }) {
                    Text(breakDetail(violation)).font(.caption).foregroundStyle(Theme.secondaryText)
                }
            } else if let warning = findings.first(where: { $0.severity == .warning && $0.code != .missingRecord }) {
                badge(FindingBadge(text: warning.code.shortLabel, severity: .warning))
            }
            if findings.contains(where: { $0.code == .lateEntry }), let recorded = lastRecorded {
                FindingBadge(text: String(localized: "nachgetragen \(recorded.formatted(.dateTime.day().month(.defaultDigits)))"),
                             color: Theme.secondaryText, filled: false)
                    .accessibilityIdentifier("dayLate-\(date.iso)")
            }
        }
    }

    /// "30 von 45 min": the breaks taken and the breaks required (§ 4).
    private func breakDetail(_ finding: Finding) -> String {
        let required = store.legalWork(day) > 32_400 ? 45 : 30
        return String(localized: "\((finding.seconds ?? 0) / 60) von \(required) min")
    }

    private func badge(_ view: FindingBadge) -> some View {
        view.accessibilityIdentifier("dayBadge-\(date.iso)")
    }

    /// The home-zone day of the latest recording, as the check and the statement remark count it.
    private var lastRecorded: Date? {
        day.entries.compactMap { $0.details?.recordedAt }.max().map { LocalDate(date: $0, calendar: store.homeCalendar).date() }
    }
}
