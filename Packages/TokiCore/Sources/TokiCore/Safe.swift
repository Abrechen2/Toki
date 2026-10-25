import Foundation

/// Conversions for numbers that come from files. `Int(Double)` traps on NaN, infinity and values
/// outside Int's range, so everything from outside goes through here.
public enum Safe {
    /// Hours → whole seconds, or nil when not finite or outside 0...limit (±limit if negative allowed).
    public static func seconds(hours: Double, limitHours: Double, allowNegative: Bool = false) -> Int? {
        guard hours.isFinite, abs(hours) <= limitHours, allowNegative || hours >= 0 else { return nil }
        return Int((hours * 3600).rounded())
    }

    /// Time interval → whole seconds, or nil when not finite or outside the range.
    public static func seconds(interval: TimeInterval, in range: ClosedRange<Double>) -> Int? {
        guard interval.isFinite, range.contains(interval) else { return nil }
        return Int(interval.rounded())
    }
}

public enum SnapshotError: Error, Equatable {
    case invalidSettings
    case invalidDay(LocalDate)
    /// The file was written by a newer version of the app.
    case unsupportedVersion
}

/// Limits a stored value may have; anything outside means a broken or manipulated file.
enum Limits {
    static let day = 86400
    static let maxOvertimeSeconds = 100_000 * 3600
    static let maxAdjustmentSeconds = 1000 * 3600

    static func isValid(_ settings: Settings) -> Bool {
        // Ranges, not abs(): abs(Int.min) traps.
        guard (-maxOvertimeSeconds...maxOvertimeSeconds).contains(settings.initialOvertimeSeconds),
              settings.anchor.value.isFinite, abs(settings.anchor.value) <= 10_000,
              settings.entitlementPerYear.isFinite, (0...366).contains(settings.entitlementPerYear),
              settings.schedule.days.allSatisfy({ (1...7).contains($0.key) && isValid($0.value) }),
              settings.scheduleChanges.count <= 1000,
              settings.scheduleChanges.allSatisfy({ $0.schedule.days.allSatisfy { (1...7).contains($0.key) && isValid($0.value) } }),
              settings.compliance.map({ isValid($0 as CompliancePolicy) }) ?? true,
              settings.statements.count <= 10_000,
              settings.statements.allSatisfy(isValid), isValid(settings.presets) else { return false }
        if let office = settings.office {
            guard office.latitude.isFinite, (-90...90).contains(office.latitude),
                  office.longitude.isFinite, (-180...180).contains(office.longitude),
                  office.radius.isFinite, (1...10_000).contains(office.radius) else { return false }
        }
        return true
    }

    static func isValid(_ policy: CompliancePolicy) -> Bool {
        if let opening = policy.openingBalance,
           !(-maxOvertimeSeconds...maxOvertimeSeconds).contains(opening.seconds) { return false }
        if let zone = policy.homeZoneID, TimeZone(identifier: zone) == nil { return false }
        return policy.versions.count <= 1000 && policy.versions.allSatisfy { isValid($0.rules) }
    }

    static func isValid(_ rules: ComplianceRules) -> Bool {
        let seconds = -maxOvertimeSeconds...maxOvertimeSeconds
        if case .cappedPerDay(let cap) = rules.travelCredit, !(0...day).contains(cap) { return false }
        if case .percent(let percent) = rules.travelCredit, !(0...100).contains(percent) { return false }
        return [rules.weekendMinimumSeconds, rules.upperLimitSeconds, rules.lowerLimitSeconds]
            .allSatisfy { $0.map(seconds.contains) ?? true }
            && (rules.autoBreakStartSeconds.map { (0...(2 * day)).contains($0) } ?? true)
            && (0...1000).contains(rules.holidaySurchargePercent)
            && (LocationDay.minimumRetentionDays...3650).contains(rules.visitRetentionDays) && (1...28).contains(rules.reminderDay)
    }

    /// Balances and hour columns within the account bounds, at most one row per day of a month,
    /// so a crafted backup cannot overflow the totals.
    static func isValid(_ statement: MonthStatement) -> Bool {
        let seconds = -maxOvertimeSeconds...maxOvertimeSeconds
        guard seconds.contains(statement.closingBalanceSeconds), seconds.contains(statement.openingBalanceSeconds),
              (1...10_000).contains(statement.revision), statement.rows.count <= 31,
              (statement.openObligations?.count ?? 0) <= 1000, isValid(statement.rules) else { return false }
        return statement.rows.allSatisfy { row in
            [row.legalWork, row.travel, row.target, row.credit, row.delta].allSatisfy { $0.map(seconds.contains) ?? true }
        }
    }

    static func isValid(_ presets: PresetSettings) -> Bool {
        PresetSettings.maxShownRange.contains(presets.maxShown) && presets.own.count <= PresetSettings.maxOwn
            && isValid(presets.officeUsage) && isValid(presets.lastDayUsage) && presets.own.allSatisfy(isValid)
    }

    static func isValid(_ usage: PresetUsage) -> Bool { (0...1_000_000).contains(usage.count) }

    static func isValid(_ preset: WorkPreset) -> Bool {
        (1...WorkPreset.maxBlocks).contains(preset.blocks.count) && preset.name.count <= 200
            && isValid(preset.usage) && preset.blocks.allSatisfy(isValid)
    }

    /// Times like an entry's; breaks ordered and inside the block; zones must exist.
    static func isValid(_ block: PresetBlock) -> Bool {
        for id in [block.startZoneID, block.endZoneID].compactMap({ $0 }) where TimeZone(identifier: id) == nil {
            return false
        }
        guard (0..<(2 * day)).contains(block.startSeconds), (0...(4 * day)).contains(block.endSeconds),
              (0...day).contains(block.breakSeconds), (block.breaks?.count ?? 0) <= 20 else { return false }
        return (block.breaks ?? []).allSatisfy {
            $0.startSeconds >= block.startSeconds && $0.startSeconds <= $0.endSeconds && $0.endSeconds <= block.normalizedEnd
        }
    }

    static func isValid(_ template: DayTemplate) -> Bool {
        (0...day).contains(template.targetSeconds) && (0...(2 * day)).contains(template.startSeconds)
            && (0...(2 * day)).contains(template.endSeconds) && (0...day).contains(template.breakSeconds)
    }

    static func isValid(_ record: DayRecord) -> Bool {
        if let credit = record.credit, !(credit.days.isFinite && credit.days > 0 && credit.days <= 10) { return false }
        if let correction = record.vacationCorrection,
           !(correction.days.isFinite && abs(correction.days) <= 400) { return false }
        return (0...day).contains(record.targetSeconds)
            && (-maxAdjustmentSeconds...maxAdjustmentSeconds).contains(record.adjustmentSeconds)
            && record.entries.allSatisfy(isValid)
    }

    /// Breaks and gaps must be ordered intervals inside the entry, zones must exist.
    static func isValid(_ details: EntryDetails, in entry: TimeEntry) -> Bool {
        for id in [details.startZoneID, details.endZoneID].compactMap({ $0 }) where TimeZone(identifier: id) == nil {
            return false
        }
        let breaks = details.breaks ?? []
        let gaps = details.gaps ?? []
        guard breaks.count <= 100, gaps.count <= 100 else { return false }
        let intervals = breaks.map { ($0.startSeconds, $0.endSeconds) } + gaps.map { ($0.startSeconds, $0.endSeconds) }
        for (start, end) in intervals {
            guard (0...(4 * day)).contains(start), (0...(4 * day)).contains(end), start <= end else { return false }
        }
        // A running stamp (start, no end) may already have finished breaks and one open break.
        guard let entryStart = entry.startSeconds else { return breaks.isEmpty && details.openBreakStart == nil }
        if let open = details.openBreakStart {
            guard entry.endSeconds == nil, (entryStart...(4 * day)).contains(open) else { return false }
        }
        let entryEnd = entry.endSeconds ?? 4 * day
        return breaks.allSatisfy { $0.startSeconds >= entryStart && $0.endSeconds <= entryEnd }
    }

    static func isValid(_ entry: TimeEntry) -> Bool {
        if let start = entry.startSeconds, !(0..<(2 * day)).contains(start) { return false }
        if let end = entry.endSeconds, !(0...(4 * day)).contains(end) { return false }
        if let fraction = entry.dayFraction, !(fraction.isFinite && fraction > 0 && fraction <= 1) { return false }
        if let details = entry.details, !isValid(details, in: entry) { return false }
        return (0...day).contains(entry.breakSeconds)
    }
}
