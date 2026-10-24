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
}
