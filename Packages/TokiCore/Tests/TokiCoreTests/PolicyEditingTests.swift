import Foundation
import Testing
@testable import TokiCore

@Suite("PolicyEditing")
struct PolicyEditingTests {
    let today = LocalDate(2026, 10, 24)

    @Test func switchOnCreatesNeutralFirstVersion() {
        var settings = Settings.default
        settings.switchComplianceOn(today: today)
        let version = settings.compliance?.versions.first
        #expect(settings.compliance?.versions.count == 1)
        #expect(version?.documentationFrom == today)
        #expect(version?.accountRulesFrom == today)
        #expect(version?.rules == ComplianceRules())
    }

    @Test func switchOnAgainWhileOnChangesNothing() {
        var settings = Settings.default
        settings.switchComplianceOn(today: today)
        let before = settings.compliance
        settings.switchComplianceOn(today: today)
        #expect(settings.compliance == before)
    }

    @Test func switchOnAfterOffCopiesLastRules() {
        var settings = Settings.default
        settings.switchComplianceOn(today: LocalDate(2026, 9, 1))
        settings.compliance?.updateRules({ var r = ComplianceRules(); r.reminderDay = 9; return r }(), today: LocalDate(2026, 9, 2))
        settings.compliance?.switchOff(today: LocalDate(2026, 10, 1))
        #expect(settings.compliance?.isOn(today: today) == false)
        settings.switchComplianceOn(today: today)
        #expect(settings.compliance?.versions.count == 3)
        #expect(settings.compliance?.versions.last?.rules.reminderDay == 9)
        #expect(settings.compliance?.isOn(today: today) == true)
        #expect(settings.compliance?.version(on: LocalDate(2026, 9, 15))?.rules.reminderDay == 9)
    }

    @Test func switchOffWithoutStatementsRemovesTheMode() {
        var settings = Settings.default
        settings.switchComplianceOn(today: LocalDate(2026, 9, 1))
        settings.scheduleChanges = [ScheduleChange(from: LocalDate(2026, 11, 1), schedule: .standard)]
        settings.holidayOptions.assumptionDay = false
        #expect(settings.switchOffRemovesDocumentation)
        settings.switchComplianceOff(today: today)
        #expect(settings.compliance == nil)
        // Owner decision D1: "Aus" resets everything the mode brought.
        #expect(settings.scheduleChanges.isEmpty)
        #expect(settings.holidayOptions == HolidayOptions())
    }

    @Test func switchOffWithStatementsEndsTheVersionYesterday() {
        var settings = Settings.default
        settings.switchComplianceOn(today: LocalDate(2026, 9, 1))
        settings.statements = [MonthStatement(month: LocalDate(2026, 9, 1), revision: 1, createdAt: Date(),
                                              closingBalanceSeconds: 0, openingBalanceSeconds: 0, header: "",
                                              rules: ComplianceRules(), rows: [])]
        settings.scheduleChanges = [ScheduleChange(from: LocalDate(2026, 11, 1), schedule: .standard)]
        #expect(!settings.switchOffRemovesDocumentation)
        settings.switchComplianceOff(today: today)
        #expect(settings.scheduleChanges.count == 1, "with statements the past keeps its settings")
        #expect(settings.compliance?.versions.first?.until == LocalDate(2026, 10, 23))
        #expect(settings.compliance?.isOn(today: today) == false)
    }

    @Test func editsOnTheStartDayStayInOneVersion() {
        var settings = Settings.default
        settings.switchComplianceOn(today: today)
        var rules = ComplianceRules()
        rules.weekendMinimumSeconds = 29700
        settings.compliance?.updateRules(rules, today: today)
        #expect(settings.compliance?.versions.count == 1)
        #expect(settings.compliance?.currentRules.weekendMinimumSeconds == 29700)
    }

    @Test func editsLaterStartANewVersionAndKeepThePast() {
        var settings = Settings.default
        settings.switchComplianceOn(today: LocalDate(2026, 10, 1))
        var rules = ComplianceRules()
        rules.travelCredit = .percent(50)
        settings.compliance?.updateRules(rules, today: today)
        let policy = settings.compliance!
        #expect(policy.versions.count == 2)
        #expect(policy.version(on: LocalDate(2026, 10, 10))?.rules.travelCredit == .full)
        #expect(policy.version(on: today)?.rules.travelCredit == .percent(50))
    }

    @Test func accountRulesNeverStartBeforeDocumentation() {
        var settings = Settings.default
        settings.switchComplianceOn(today: today)
        settings.compliance?.setAccountRulesFrom(LocalDate(2027, 1, 1))
        settings.compliance?.setDocumentationFrom(LocalDate(2027, 2, 1))
        #expect(settings.compliance?.versions[0].accountRulesFrom == LocalDate(2027, 2, 1))
        settings.compliance?.setAccountRulesFrom(LocalDate(2026, 12, 1))
        #expect(settings.compliance?.versions[0].accountRulesFrom == LocalDate(2027, 2, 1))
    }

    private func chainAfterRuleChange() -> Settings {
        var settings = Settings.default
        settings.switchComplianceOn(today: LocalDate(2026, 11, 1))
        var rules = ComplianceRules()
        rules.travelCredit = .percent(50)
        settings.compliance?.updateRules(rules, today: LocalDate(2026, 12, 15))
        return settings
    }

    @Test func displayedStartIsTheChainStartAfterALaterChange() {
        let policy = chainAfterRuleChange().compliance!
        #expect(policy.versions.count == 2)
        #expect(policy.documentationStart == LocalDate(2026, 11, 1))
        #expect(policy.accountStart == LocalDate(2026, 11, 1))
    }

    @Test func movingTheStartEditsOnlyTheFirstVersion() {
        var policy = chainAfterRuleChange().compliance!
        policy.setDocumentationFrom(LocalDate(2026, 10, 15))
        #expect(policy.versions[0].documentationFrom == LocalDate(2026, 10, 15))
        #expect(policy.versions[1].documentationFrom == LocalDate(2026, 12, 15))
        #expect(policy.version(on: LocalDate(2026, 12, 20))?.rules.travelCredit == .percent(50))
        #expect(policy.version(on: LocalDate(2026, 11, 20))?.rules.travelCredit == .full)
    }

    @Test func movingPastTheFirstVersionIsClamped() {
        var policy = chainAfterRuleChange().compliance!
        policy.setDocumentationFrom(LocalDate(2027, 3, 1))
        #expect(policy.versions[0].documentationFrom == LocalDate(2026, 12, 14))
        // The account start is not clamped: it applies to every version of the chain (review R5).
        policy.setAccountRulesFrom(LocalDate(2027, 3, 1))
        #expect(policy.versions.map(\.accountRulesFrom) == [LocalDate(2027, 3, 1), LocalDate(2027, 3, 1)])
        #expect(policy.accountStart == LocalDate(2027, 3, 1))
        #expect(!policy.governsAccount(LocalDate(2026, 12, 14)))
        #expect(policy.versions[1].documentationFrom == LocalDate(2026, 12, 15))
        #expect(policy.version(on: LocalDate(2026, 12, 20))?.rules.travelCredit == .percent(50))
    }

    /// Review round 2, R5: v1 01.09.–14.09., v2 from 15.09. (rule change), account rules from 01.11.;
    /// moving "Kontoregeln ab" to 01.10. governs exactly 01.10. on.
    @Test func accountStartAppliesAcrossARuleSplit() {
        var settings = Settings.default
        settings.switchComplianceOn(today: LocalDate(2026, 9, 1))
        settings.compliance?.setAccountRulesFrom(LocalDate(2026, 11, 1))
        var rules = ComplianceRules()
        rules.travelCredit = .percent(50)
        settings.compliance?.updateRules(rules, today: LocalDate(2026, 9, 15))
        var policy = settings.compliance!
        #expect(policy.versions.map(\.accountRulesFrom) == [LocalDate(2026, 11, 1), LocalDate(2026, 11, 1)])

        policy.setAccountRulesFrom(LocalDate(2026, 10, 1))
        #expect(policy.accountStart == LocalDate(2026, 10, 1))
        #expect(!policy.governsAccount(LocalDate(2026, 9, 14)))
        #expect(!policy.governsAccount(LocalDate(2026, 9, 30)))
        #expect(policy.governsAccount(LocalDate(2026, 10, 1)))
        #expect(policy.governsAccount(LocalDate(2026, 10, 31)))

        // Earlier than the split: each version from max(start, its own begin).
        policy.setAccountRulesFrom(LocalDate(2026, 9, 5))
        #expect(policy.versions.map(\.accountRulesFrom) == [LocalDate(2026, 9, 5), LocalDate(2026, 9, 15)])
        #expect(!policy.governsAccount(LocalDate(2026, 9, 4)))
        #expect(policy.governsAccount(LocalDate(2026, 9, 14)))
        #expect(policy.governsAccount(LocalDate(2026, 9, 15)))

        // A later documentation start pulls the account start along, across the chain.
        policy.setDocumentationFrom(LocalDate(2026, 9, 10))
        #expect(policy.accountStart == LocalDate(2026, 9, 10))
        #expect(policy.versions.map(\.accountRulesFrom) == [LocalDate(2026, 9, 10), LocalDate(2026, 9, 15)])
        // An earlier one leaves it where it is.
        policy.setDocumentationFrom(LocalDate(2026, 8, 20))
        #expect(policy.versions[0].documentationFrom == LocalDate(2026, 8, 20))
        #expect(policy.accountStart == LocalDate(2026, 9, 10))
        #expect(!policy.governsAccount(LocalDate(2026, 9, 1)))
    }
}
