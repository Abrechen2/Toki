import SwiftUI
import TokiCore

/// Dark colours modelled on the look of classic iOS time trackers.
enum Theme {
    static let accent = Color(red: 0x4A / 255, green: 0x9B / 255, blue: 0xFF / 255)
    static let positive = Color(red: 0x5A / 255, green: 0xC7 / 255, blue: 0x77 / 255)
    static let negative = Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x52 / 255)
    static let weekend = Color(red: 0xF0 / 255, green: 0x94 / 255, blue: 0x3A / 255)
    static let card = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let secondaryText = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255)
    /// Passive travel blocks in the timeline of documented days.
    static let travel = Color(red: 0x9B / 255, green: 0x7B / 255, blue: 0xFF / 255)

    // Text tones: numbers and words in colour use these lighter shades; the saturated colours
    // above stay for fills, borders and buttons.
    static let positiveText = Color(red: 0x7B / 255, green: 0xE2 / 255, blue: 0x9A / 255)
    static let negativeText = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x84 / 255)
    static let warningText = Color(red: 0xF7 / 255, green: 0xB3 / 255, blue: 0x6B / 255)
    static let travelText = Color(red: 0xC3 / 255, green: 0xA6 / 255, blue: 0xFF / 255)
    /// Dark green behind the light green text of the ArbZG badge and the "ok" badge.
    static let positiveBackground = Color(red: 0x12 / 255, green: 0x30 / 255, blue: 0x1C / 255)
    /// Red fill of a violation badge; carries white text.
    static let violationFill = Color(red: 0xC9 / 255, green: 0x3A / 255, blue: 0x33 / 255)
    /// Dark blue behind a chosen tile (blue frame).
    static let selectedFill = Color(red: 0x10 / 255, green: 0x24 / 255, blue: 0x3F / 255)
    /// Dark text on orange fills.
    static let onWarning = Color(red: 0x1A / 255, green: 0x11 / 255, blue: 0)

    /// Palette for categories (index stored in `EntryCategory.colorIndex`).
    static let categoryColors: [Color] = [.red, .orange, .yellow, .green, .teal, .blue, .purple, .pink]

    static func categoryColor(_ index: Int) -> Color { categoryColors[((index % categoryColors.count) + categoryColors.count) % categoryColors.count] }

    static func overtimeColor(_ seconds: Int) -> Color {
        if abs(seconds) < 30 { return secondaryText }
        return seconds > 0 ? positiveText : negativeText
    }
}

extension EntryKind {
    var localizedName: String {
        switch self {
        case .work: return String(localized: "Arbeit")
        case .vacation: return String(localized: "Urlaub")
        case .sick: return String(localized: "Krankheit")
        case .childSick: return String(localized: "Kind krank")
        case .publicHoliday: return String(localized: "Feiertag")
        case .specialLeave: return String(localized: "Sonderurlaub")
        case .overtimeReduction: return String(localized: "Überstundenabbau")
        case .separateTime: return String(localized: "Sonderzeit")
        case .passiveTravel: return String(localized: "Reise passiv")
        case .appointment: return String(localized: "Arzttermin")
        case .replacementRest: return String(localized: "Ersatzruhetag")
        }
    }

    /// The name on a day: documented days call a day of overtime reduction "Ausgleichstag".
    func name(documented: Bool) -> String {
        documented && self == .overtimeReduction ? String(localized: "Ausgleichstag") : localizedName
    }

    var symbol: String {
        switch self {
        case .work: return "clock"
        case .vacation: return "beach.umbrella"
        case .sick: return "cross.case"
        case .childSick: return "figure.and.child.holdinghands"
        case .publicHoliday: return "calendar"
        case .specialLeave: return "gift"
        case .overtimeReduction: return "hourglass"
        case .separateTime: return "tag"
        case .passiveTravel: return "airplane"
        case .appointment: return "stethoscope"
        case .replacementRest: return "bed.double"
        }
    }
}

extension Activity {
    var localizedName: String {
        switch self {
        case .work: return String(localized: "Arbeit")
        case .meal: return String(localized: "Geschäftsessen")
        case .travel: return String(localized: "Reise passiv")
        }
    }

    /// One word for tight places (the stamping card's activity button): "Arbeit", "Reise", "Essen".
    var shortName: String {
        switch self {
        case .work: return String(localized: "Arbeit")
        case .meal: return String(localized: "Essen")
        case .travel: return String(localized: "Reise")
        }
    }

    /// Bar colour in the timeline: work blue, travel violet, business meal orange.
    var color: Color {
        switch self {
        case .work: return Theme.accent
        case .meal: return Theme.weekend
        case .travel: return Theme.travel
        }
    }
}

extension UncertainReason {
    var localizedName: String {
        switch self {
        case .missingEnd: return String(localized: "Ende fehlt")
        case .overnight: return String(localized: "über Mitternacht")
        case .longDay: return String(localized: "über 12 Stunden")
        case .unusualTime: return String(localized: "ungewöhnliche Uhrzeit")
        case .nonWorkday: return String(localized: "Wochenende/Feiertag")
        case .shortVisit: return String(localized: "kurzer Besuch")
        }
    }
}

/// Hours as the documentation mode shows them: clock values ("8:15", "+2:45", as in the
/// statement); elsewhere the legacy "8h 15m".
enum Hours {
    static func plain(_ seconds: Int, clock: Bool) -> String {
        clock ? StatementFormat.hours(seconds) : HoursFormat.plain(seconds)
    }

    static func signed(_ seconds: Int, clock: Bool) -> String {
        clock ? StatementFormat.signed(seconds) : HoursFormat.signed(seconds)
    }

    /// "11:00 h" inside a sentence.
    static func text(_ seconds: Int) -> String { "\(StatementFormat.hours(seconds)) h" }
}

enum DateText {
    static func weekdayShort(_ date: LocalDate) -> String {
        date.date().formatted(.dateTime.weekday(.abbreviated))
    }

    static func dayMonth(_ date: LocalDate) -> String {
        date.date().formatted(.dateTime.day(.twoDigits).month(.twoDigits))
    }

    static func long(_ date: LocalDate) -> String {
        date.date().formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    static func medium(_ date: LocalDate) -> String {
        date.date().formatted(date: .abbreviated, time: .omitted)
    }

    /// Short day title for narrow navigation bars, e.g. "Di., 29. Sept. 2026".
    static func title(_ date: LocalDate) -> String {
        date.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// "Do 08:00" (24-hour clock in both languages) in `zone`; `withDate` adds "dd.MM." for long spans.
    static func weekdayClock(_ instant: Date, zone: TimeZone, withDate: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = LocalDate(date: instant, calendar: calendar)
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated)
        if withDate { style = style.day(.twoDigits).month(.twoDigits) }
        style.timeZone = zone
        return "\(instant.formatted(style)) \(HoursFormat.clock(Timeline.seconds(of: instant, on: day, zone: zone)))"
    }

    static func monthYear(_ date: LocalDate) -> String {
        date.date().formatted(.dateTime.month(.wide).year())
    }
}

/// Summary tile used on month, vacation and overview screens.
struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    var color: Color = .primary
    /// Small line under the value, e.g. "ArbZG 5h 15m".
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
            if let caption {
                Text(caption).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension StatTile {
    /// "Ist": the credit the balance is computed from, the ArbZG working time below where it differs.
    init(hours: ActualHours, title: LocalizedStringKey, clock: Bool = false) {
        self.init(title: title, value: Hours.plain(hours.actualSeconds, clock: clock),
                  caption: hours.legalWorkCaptionSeconds.map { String(localized: "ArbZG \(Hours.plain($0, clock: clock))") })
    }
}

extension View {
    /// Inline navigation title that shrinks instead of being cut off between toolbar buttons
    /// (long German month names); the bar keeps `text` as its title for accessibility.
    /// `subtitle` adds a small grey line under it (place and zone of a documented day).
    func compactTitle(_ text: String, subtitle: String? = nil) -> some View {
        navigationTitle(text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(text).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                        if let subtitle {
                            Text(subtitle).font(.caption).foregroundStyle(Theme.secondaryText)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .accessibilityIdentifier("daySubtitle")
                        }
                    }
                }
            }
    }
}

extension CloseStatus {
    var isOverdue: Bool { if case .overdue = self { true } else { false } }
}

enum TimeOfDay {
    /// DatePicker binding for seconds from midnight on `date`. Sets hour/minute instead of adding
    /// seconds, so DST change days show the right time; values past midnight wrap.
    static func binding(_ seconds: Binding<Int>, on date: LocalDate) -> Binding<Date> {
        let midnight = date.date()
        return Binding(
            get: {
                let value = seconds.wrappedValue % 86400
                return Calendar.current.date(bySettingHour: value / 3600, minute: value % 3600 / 60,
                                             second: 0, of: midnight) ?? midnight
            },
            set: { newValue in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                seconds.wrappedValue = (parts.hour ?? 0) * 3600 + (parts.minute ?? 0) * 60
            }
        )
    }
}

extension LocalDate {
    /// Numeric date in the user's language (16.11.2026 / 11/16/2026); files keep the German form.
    /// Two-digit day and month like the date pickers, e.g. "01.09.2026" (German).
    var display: String { date().formatted(.dateTime.day(.twoDigits).month(.twoDigits).year()) }

    /// Bridge for SwiftUI DatePicker bindings.
    static func binding(_ source: Binding<LocalDate>) -> Binding<Date> {
        Binding(get: { source.wrappedValue.date() },
                set: { source.wrappedValue = LocalDate(date: $0, calendar: .current) })
    }
}
