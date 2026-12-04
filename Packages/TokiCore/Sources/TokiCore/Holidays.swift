import Foundation

/// Public holidays by region: the German federal states (`nationwide` = only the national ones), Austria
/// (the 13 national holidays) and Switzerland (only the federal 1 August; the rest is cantonal, add it as
/// own free days).
public enum HolidayRegion: String, Codable, CaseIterable, Sendable {
    case nationwide, badenWuerttemberg, bavaria, berlin, brandenburg, bremen, hamburg, hesse,
         mecklenburgVorpommern, lowerSaxony, northRhineWestphalia, rhinelandPalatinate, saarland,
         saxony, saxonyAnhalt, schleswigHolstein, thuringia, austria, switzerland

    public var germanName: String {
        switch self {
        case .nationwide: return "Nur bundesweite"
        case .badenWuerttemberg: return "Baden-Württemberg"
        case .bavaria: return "Bayern"
        case .berlin: return "Berlin"
        case .brandenburg: return "Brandenburg"
        case .bremen: return "Bremen"
        case .hamburg: return "Hamburg"
        case .hesse: return "Hessen"
        case .mecklenburgVorpommern: return "Mecklenburg-Vorpommern"
        case .lowerSaxony: return "Niedersachsen"
        case .northRhineWestphalia: return "Nordrhein-Westfalen"
        case .rhinelandPalatinate: return "Rheinland-Pfalz"
        case .saarland: return "Saarland"
        case .saxony: return "Sachsen"
        case .saxonyAnhalt: return "Sachsen-Anhalt"
        case .schleswigHolstein: return "Schleswig-Holstein"
        case .thuringia: return "Thüringen"
        case .austria: return "Österreich"
        case .switzerland: return "Schweiz (nur 1. August)"
        }
    }
}

/// Local holiday variants that depend on the community.
public struct HolidayOptions: Codable, Hashable, Sendable {
    /// Mariä Himmelfahrt in Bavaria (valid in most, not all, communities).
    public var assumptionDay = true
    /// Augsburger Friedensfest (8 August, city of Augsburg only).
    public var augsburgPeaceFestival = false
    /// Own free days: cantonal holidays, company holidays, bridge days.
    public var extraDays: [CustomFreeDay] = []

    public init(assumptionDay: Bool = true, augsburgPeaceFestival: Bool = false, extraDays: [CustomFreeDay] = []) {
        self.assumptionDay = assumptionDay
        self.augsburgPeaceFestival = augsburgPeaceFestival
        self.extraDays = extraDays
    }

    private enum CodingKeys: String, CodingKey { case assumptionDay, augsburgPeaceFestival, extraDays }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        assumptionDay = try c.decodeIfPresent(Bool.self, forKey: .assumptionDay) ?? true
        augsburgPeaceFestival = try c.decodeIfPresent(Bool.self, forKey: .augsburgPeaceFestival) ?? false
        extraDays = try c.decodeIfPresent([CustomFreeDay].self, forKey: .extraDays) ?? []
    }
}

/// A free day the user adds: one date, or the same date every year from the given year on.
public struct CustomFreeDay: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var date: LocalDate
    public var name: String
    public var yearly: Bool

    public init(id: UUID = UUID(), date: LocalDate, name: String, yearly: Bool = false) {
        self.id = id
        self.date = date
        self.name = name
        self.yearly = yearly
    }

    /// The date this day falls on in `year`, if it does.
    func date(in year: Int) -> LocalDate? {
        if !yearly { return date.year == year ? date : nil }
        guard year >= date.year else { return nil }
        // 29 February exists only in leap years.
        if date.month == 2 && date.day == 29 && !(year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) { return nil }
        return LocalDate(year, date.month, date.day)
    }
}

public enum Holidays {
    /// Public holidays with the default community options.
    public static func dates(year: Int, region: HolidayRegion) -> [LocalDate: String] {
        dates(year: year, region: region, options: HolidayOptions())
    }

    /// Public holidays of `year` in `region`, keyed by date, valued by German name.
    /// Bavaria includes Mariä Himmelfahrt (valid in most Bavarian communities) unless `options` turn it off.
    public static func dates(year: Int, region: HolidayRegion, options: HolidayOptions) -> [LocalDate: String] {
        var result = regional(year: year, region: region, options: options)
        for extra in options.extraDays {
            if let date = extra.date(in: year) { result[date] = extra.name.isEmpty ? "Freier Tag" : extra.name }
        }
        return result
    }

    private static func regional(year: Int, region: HolidayRegion, options: HolidayOptions) -> [LocalDate: String] {
        let easter = easterSunday(year)
        if region == .switzerland { return [LocalDate(year, 8, 1): "Bundesfeiertag"] }
        if region == .austria {
            return [
                LocalDate(year, 1, 1): "Neujahr",
                LocalDate(year, 1, 6): "Heilige Drei Könige",
                easter.adding(days: 1): "Ostermontag",
                LocalDate(year, 5, 1): "Staatsfeiertag",
                easter.adding(days: 39): "Christi Himmelfahrt",
                easter.adding(days: 50): "Pfingstmontag",
                easter.adding(days: 60): "Fronleichnam",
                LocalDate(year, 8, 15): "Mariä Himmelfahrt",
                LocalDate(year, 10, 26): "Nationalfeiertag",
                LocalDate(year, 11, 1): "Allerheiligen",
                LocalDate(year, 12, 8): "Mariä Empfängnis",
                LocalDate(year, 12, 25): "Christtag",
                LocalDate(year, 12, 26): "Stefanitag",
            ]
        }
        var result: [LocalDate: String] = [
            LocalDate(year, 1, 1): "Neujahr",
            easter.adding(days: -2): "Karfreitag",
            easter.adding(days: 1): "Ostermontag",
            LocalDate(year, 5, 1): "Tag der Arbeit",
            easter.adding(days: 39): "Christi Himmelfahrt",
            easter.adding(days: 50): "Pfingstmontag",
            LocalDate(year, 10, 3): "Tag der Deutschen Einheit",
            LocalDate(year, 12, 25): "1. Weihnachtstag",
            LocalDate(year, 12, 26): "2. Weihnachtstag",
        ]
        func add(_ date: LocalDate, _ name: String, _ regions: Set<HolidayRegion>) {
            if regions.contains(region) { result[date] = name }
        }
        add(LocalDate(year, 1, 6), "Heilige Drei Könige", [.badenWuerttemberg, .bavaria, .saxonyAnhalt])
        if year >= 2019 { add(LocalDate(year, 3, 8), "Internationaler Frauentag", [.berlin]) }
        if year >= 2023 { add(LocalDate(year, 3, 8), "Internationaler Frauentag", [.mecklenburgVorpommern]) }
        add(easter.adding(days: 60), "Fronleichnam",
            [.badenWuerttemberg, .bavaria, .hesse, .northRhineWestphalia, .rhinelandPalatinate, .saarland])
        add(LocalDate(year, 8, 15), "Mariä Himmelfahrt",
            options.assumptionDay ? [.bavaria, .saarland] : [.saarland])
        if options.augsburgPeaceFestival { add(LocalDate(year, 8, 8), "Augsburger Friedensfest", [.bavaria]) }
        if year >= 2019 { add(LocalDate(year, 9, 20), "Weltkindertag", [.thuringia]) }
        add(LocalDate(year, 10, 31), "Reformationstag",
            [.brandenburg, .bremen, .hamburg, .mecklenburgVorpommern, .lowerSaxony, .saxony, .saxonyAnhalt,
             .schleswigHolstein, .thuringia])
        add(LocalDate(year, 11, 1), "Allerheiligen",
            [.badenWuerttemberg, .bavaria, .northRhineWestphalia, .rhinelandPalatinate, .saarland])
        add(repentanceDay(year), "Buß- und Bettag", [.saxony])
        return result
    }

    /// Anonymous Gregorian algorithm (Meeus/Jones/Butcher).
    static func easterSunday(_ year: Int) -> LocalDate {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return LocalDate(year, month, day)
    }

    /// Wednesday before 23 November.
    static func repentanceDay(_ year: Int) -> LocalDate {
        var date = LocalDate(year, 11, 22)
        while date.weekday != 4 { date = date.adding(days: -1) }
        return date
    }
}
