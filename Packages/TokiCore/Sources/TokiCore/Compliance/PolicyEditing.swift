import Foundation

extension CompliancePolicy {
    /// The version that is still open (no `until`), if any.
    public var openVersion: PolicyVersion? { versions.last { $0.until == nil } }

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

    /// Moves the start of the open version; the account never starts before the documentation.
    public mutating func setDocumentationFrom(_ date: LocalDate) {
        guard let index = versions.lastIndex(where: { $0.until == nil }) else { return }
        versions[index].documentationFrom = date
        versions[index].accountRulesFrom = max(versions[index].accountRulesFrom, date)
    }

    public mutating func setAccountRulesFrom(_ date: LocalDate) {
        guard let index = versions.lastIndex(where: { $0.until == nil }) else { return }
        versions[index].accountRulesFrom = max(date, versions[index].documentationFrom)
    }
}

extension Settings {
    /// Starts the mode today: a first policy with neutral defaults, or a new version that copies the
    /// rules of the last one. Does nothing while the mode is already on.
    public mutating func switchComplianceOn(today: LocalDate) {
        var policy = compliance ?? CompliancePolicy(versions: [])
        if policy.isOn(today: today) && !policy.versions.isEmpty { return }
        let rules = policy.versions.last?.rules ?? ComplianceRules()
        policy.versions.append(PolicyVersion(documentationFrom: today, accountRulesFrom: today, rules: rules))
        compliance = policy
    }
}
