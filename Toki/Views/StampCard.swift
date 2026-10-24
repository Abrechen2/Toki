import SwiftUI
import TokiCore

/// "Heute" card of the documentation mode: stamp in, take a break, switch the activity, stamp out.
struct StampCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(header)
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Text(Self.zoneName).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if let running = store.runningStamp {
                RunningStampView(running: running)
            } else {
                Button { store.stampIn(.work, at: Date()) } label: {
                    Text("Kommen").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(Theme.positive, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("stampIn")
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }

    /// "Heute · Mo 03.05. · Büro, per Standort": place and source of the running entry, if known.
    private var header: String {
        let day = "\(DateText.weekdayShort(.today())) \(DateText.dayMonth(.today()))"
        let entry = store.runningStamp.flatMap { running in store.day(.today()).entries.first { $0.id == running.entryID } }
        let place = entry?.details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let byLocation = entry?.origin?.source == .location
        let source = [place, byLocation ? String(localized: "per Standort") : ""].filter { !$0.isEmpty }
            .joined(separator: ", ")
        return source.isEmpty ? String(localized: "Heute · \(day)") : String(localized: "Heute · \(day) · \(source)")
    }

    private static var zoneName: String {
        let zone = TimeZone.current
        return zone.localizedName(for: zone.isDaylightSavingTime() ? .shortDaylightSaving : .shortStandard,
                                  locale: .current) ?? zone.identifier
    }
}

private struct RunningStampView: View {
    @Environment(AppStore.self) private var store
    let running: AppStore.RunningStamp

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            TimelineView(.periodic(from: running.since, by: 30)) { context in
                Text(Self.elapsed(context.date.timeIntervalSince(running.since)))
                    .font(.system(size: 44, weight: .bold).monospacedDigit())
            }
            Text("seit \(running.since.formatted(.dateTime.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)))")
                .font(.subheadline).foregroundStyle(Theme.secondaryText)
            Spacer()
            activityMenu
        }
        HStack(spacing: 10) {
            Button { store.stampBreak(at: Date()) } label: {
                Text(running.onBreak ? "Pause beenden" : "Pause starten")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("stampBreak")
            Button { store.stampOut(at: Date()) } label: {
                Text("Gehen").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(Theme.negative, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("stampOut")
        }
        if let preview = autoBreakPreview {
            Label("Pause \(preview) automatisch · beim Gehen bestätigen", systemImage: "clock")
                .font(.footnote).foregroundStyle(Theme.secondaryText)
        }
    }

    private var activityMenu: some View {
        Menu {
            ForEach([Activity.work, .travel, .meal], id: \.self) { activity in
                Button(activity.localizedName) { store.switchActivity(activity, at: Date()) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(running.activity.shortName).lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").font(.caption2).accessibilityHidden(true)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Color(white: 0.17), in: Capsule())
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(running.activity.localizedName)
        .accessibilityHint("Tätigkeit wechseln")
        .accessibilityIdentifier("stampActivity")
    }

    /// Running time as `3:12`, whole minutes only.
    private static func elapsed(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// Where the automatic break will go if none is stamped, assuming a normal day of more than 6 h.
    private var autoBreakPreview: String? {
        guard running.activity == .work, !running.onBreak, !store.hasStampedBreakToday,
              let preferred = store.autoBreakStart else { return nil }
        let start = Timeline.seconds(of: running.since, on: LocalDate(date: running.since, calendar: .current), zone: .current)
        let now = start + max(0, Int(Date().timeIntervalSince(running.since)))
        let breaks = AutoBreak.breaks(start: start, end: max(now, start + 6 * 3600 + 1800), preferredStart: preferred)
        guard !breaks.isEmpty else { return nil }
        return breaks.map { "\(HoursFormat.clock($0.startSeconds))–\(HoursFormat.clock($0.endSeconds))" }
            .joined(separator: ", ")
    }
}
