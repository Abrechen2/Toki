import Foundation

extension CompliancePolicy {
    /// The version that is still open (no `until`), if any.
    public var openVersion: PolicyVersion? { versions.last { $0.until == nil } }

    /// Rules of `month` (any day of it): the version covering its last documented day, so a mode
    /// that ended mid-month keeps the rules it had; nil when no day of the month is documented.
    public func rules(forMonth month: LocalDate) -> ComplianceRules? {
        var date = month.lastOfMonth
        while date >= month.firstOfMonth {
            if let version = version(on: date) { return version.rules }
            date = date.adding(days: -1)
        }
        return nil
    }

    /// Rules shown and edited by the settings: the open version, else the last one.
    public var currentRules: ComplianceRules { (openVersion ?? versions.last)?.rules ?? ComplianceRules() }

    /// Changes the rules from `today` on. A version that starts today or later is edited in place so
    /// repeated edits on one day do not pile up empty versions.
    public mutating func updateRules(_ rules: ComplianceRules, today: LocalDate) {
        if let index = versions.lastIndex(where: { $0.until == nil }), versions[index].documentationFrom >= today {
            versions[index].rules = rules
        } else {
            change(rules, from: today)
        }
    }

    /// Index of the first version of the current contiguous chain (each linked to the next by
    /// `until + 1 == documentationFrom`), counted back from the last version.
    private var chainStartIndex: Int? {
        guard var index = versions.indices.last else { return nil }
        while index > 0, let until = versions[index - 1].until,
              until.adding(days: 1) == versions[index].documentationFrom {
            index -= 1
        }
        return index
    }

    /// Where the record of the current chain begins; later rule changes do not move it.
    public var documentationStart: LocalDate? { chainStartIndex.map { versions[$0].documentationFrom } }

    /// Where the account rules of the current chain begin.
    public var accountStart: LocalDate? { chainStartIndex.map { versions[$0].accountRulesFrom } }

    /// Moves the start of the chain's first version only. It stays after the version before the chain
    /// and cannot pass the first version's `until`; the account start follows if needed.
    public mutating func setDocumentationFrom(_ date: LocalDate) {
        guard let index = chainStartIndex else { return }
        var date = date
        if index > 0, let previous = versions[index - 1].until { date = max(date, previous.adding(days: 1)) }
        if let until = versions[index].until { date = min(date, until) }
        let account = max(versions[index].accountRulesFrom, date)
        versions[index].documentationFrom = date
        setAccountRulesFrom(account)
    }

    /// The account start for the whole chain: every version governs from `max(date, its own start)`,
    /// never before the documentation start. Not clamped to a version's `until`, so a start after a
    /// rule change leaves the earlier version documented only.
    public mutating func setAccountRulesFrom(_ date: LocalDate) {
        guard let index = chainStartIndex else { return }
        let date = max(date, versions[index].documentationFrom)
        for chained in index..<versions.count {
            versions[chained].accountRulesFrom = max(date, versions[chained].documentationFrom)
        }
    }
}

extension Settings {
    /// Starts the mode today: a first policy with neutral defaults, or a new version that copies the
    /// rules of the last one. Does nothing while the mode is already on.
    /// The home zone is fixed on the first switch-on (`zone`, the device's zone) and kept afterwards.
    public mutating func switchComplianceOn(today: LocalDate, zone: TimeZone = .current) {
        var policy = compliance ?? CompliancePolicy(versions: [])
        if policy.isOn(today: today) && !policy.versions.isEmpty { return }
        let rules = policy.versions.last?.rules ?? ComplianceRules()
        policy.versions.append(PolicyVersion(documentationFrom: today, accountRulesFrom: today, rules: rules))
        if policy.homeZoneID == nil { policy.homeZoneID = zone.identifier }
        compliance = policy
    }

    /// Without any monthly statement switching off removes the mode completely, so every day counts
    /// as before it was switched on; with statements the past keeps its rules.
    public var switchOffRemovesDocumentation: Bool { statements.isEmpty }

    /// Switches the mode off from `today`. While there is no statement everything the mode brought
    /// is reset (policy, planned schedule changes, holiday options), so all days count as before;
    /// otherwise the open version ends yesterday and the past keeps its settings.
    public mutating func switchComplianceOff(today: LocalDate) {
        if switchOffRemovesDocumentation {
            compliance = nil
            scheduleChanges = []
            holidayOptions = HolidayOptions()
        } else {
            compliance?.switchOff(today: today)
        }
    }

    /// The zone every compliance computation uses: the policy's home zone, else the device's.
    public var homeZone: TimeZone { compliance?.homeZone ?? .current }

    /// Imported settings (a myTime import carries no documentation-mode data) with the
    /// documentation mode of `current` kept: policy, schedule changes, holiday options and
    /// statements (ruling R27), and the presets of quick entry.
    public func keepingDocumentation(of current: Settings) -> Settings {
        var result = self
        result.compliance = current.compliance
        result.scheduleChanges = current.scheduleChanges
        result.holidayOptions = current.holidayOptions
        result.statements = current.statements
        result.presets = current.presets
        return result
    }
}
