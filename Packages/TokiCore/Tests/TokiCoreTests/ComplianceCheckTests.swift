import XCTest
@testable import TokiCore

final class ComplianceCheckTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let dubai = ReferenceMonth.dubai
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }

    /// Reference schedule, documented and governed from `from` with `rules` (neutral unless configured).
    private func settings(from: LocalDate = LocalDate(2027, 1, 1), opening: OpeningBalance? = nil,
                          _ configure: (inout ComplianceRules) -> Void = { _ in }) -> Settings {
        var rules = ComplianceRules()
        configure(&rules)
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: from, accountRulesFrom: from, rules: rules)],
            openingBalance: opening)
        return settings
    }

    private func day(_ date: LocalDate, _ entries: [TimeEntry], review: DayReview? = nil) -> DayRecord {
        DayRecord(date: date, targetSeconds: ReferenceMonth.schedule.targetSeconds(for: date), entries: entries,
                  review: review)
    }

    private func work(_ start: Int, _ end: Int, breaks: [(Int, Int)] = [], zone: String? = nil) -> TimeEntry {
        ReferenceMonth.work(start, end, breaks: breaks, place: "Büro", zone: zone)
    }

    /// Noon of `date` in Berlin.
    private func noon(_ date: LocalDate) -> Date { Timeline.instant(t(12), on: date, zone: berlin) }

    private func index(_ days: [DayRecord]) -> [LocalDate: DayRecord] {
        Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    }

    private func findings(_ date: LocalDate, _ days: [DayRecord], _ settings: Settings,
                          now: Date? = nil) -> [Finding] {
        ComplianceCheck.findings(for: date, days: index(days), settings: settings, homeZone: berlin,
                                 now: now ?? noon(date.adding(days: 30)))
    }

    private func codes(_ findings: [Finding]) -> [FindingCode] { findings.map(\.code) }

    // MARK: Brief

    func testReferenceMonthViolations() {
        let (settings, days) = ReferenceMonth.make()
        let all = ComplianceCheck.period(LocalDate(2027, 5, 1)...LocalDate(2027, 5, 31), days: index(days),
                                         settings: settings, homeZone: berlin, now: noon(LocalDate(2027, 6, 1)))
        let violations = all.filter { $0.severity == .violation }
        XCTAssertEqual(violations.map(\.code), [.maxDaily, .breakTotal])
        XCTAssertEqual(violations.map(\.date), [LocalDate(2027, 5, 10), LocalDate(2027, 5, 10)])
        XCTAssertEqual(violations.first?.seconds, 39600)
        XCTAssertFalse(all.contains { $0.date == LocalDate(2027, 5, 12) && $0.severity == .violation })
        let twelfth = days.first { $0.date == LocalDate(2027, 5, 12) }!
        XCTAssertEqual(DayAccounting.account(twelfth, settings: settings, homeZone: berlin).legalWorkSeconds, t(5, 15))
        XCTAssertFalse(all.contains { $0.code == .restPeriod && $0.date == LocalDate(2027, 5, 13) })
        XCTAssertFalse(all.contains { $0.code == .missingLegalBasis })
    }

    func testRestAcrossZones() {
        let settings = settings()
        let first = LocalDate(2027, 6, 7), second = LocalDate(2027, 6, 8)
        // 23:00 Dubai = 21:00 Berlin; 08:00 Berlin next day is exactly 11:00 rest.
        let abroad = [day(first, [work(t(15), t(23), zone: dubai)]), day(second, [work(t(8), t(12))])]
        XCTAssertFalse(codes(findings(second, abroad, settings)).contains(.restPeriod))

        // 23:00 Berlin, then 08:00 Dubai = 06:00 Berlin: 7:00 rest.
        let late = [day(first, [work(t(15), t(23))]), day(second, [work(t(8), t(12), zone: dubai)])]
        let rest = findings(second, late, settings).filter { $0.code == .restPeriod }
        XCTAssertEqual(rest, [Finding(code: .restPeriod, severity: .violation, date: second, seconds: 25200,
                                      relatedDate: first)])
    }

    func testTravelSplitGapIsNoBreak() {
        let date = LocalDate(2027, 6, 7)
        let travel = ReferenceMonth.travel(t(11, 10), t(11, 40), zone: "Europe/Berlin", endZone: "Europe/Berlin",
                                           place: "Kunde")
        let days = [day(date, [work(t(7), t(11)), travel, work(t(11, 50), t(15))])]
        let result = findings(date, days, settings())
        XCTAssertEqual(result.filter { $0.code == .continuousWork }.map(\.seconds), [t(7, 10)])
        XCTAssertEqual(result.filter { $0.code == .breakTotal }.map(\.seconds), [0])
    }

    func testShortPlainBreakDoesNotCount() {
        let date = LocalDate(2027, 6, 7)
        let plain = TimeEntry(kind: .work, startSeconds: t(8), endSeconds: t(12), breakSeconds: 600)
        let days = [day(date, [plain, work(t(12, 20), t(16, 30))])]
        let result = findings(date, days, settings())
        XCTAssertEqual(result.filter { $0.code == .breakTotal },
                       [Finding(code: .breakTotal, severity: .violation, date: date, seconds: 1200)])
        XCTAssertTrue(codes(result).contains(.breaksUnpositioned))
    }

    func testContinuousWork() {
        let settings = settings()
        let date = LocalDate(2027, 6, 7)
        XCTAssertTrue(codes(findings(date, [day(date, [work(t(7), t(14))])], settings)).contains(.continuousWork))
        let shortGap = day(date, [work(t(7), t(14), breaks: [(t(11), t(11, 10))])])
        XCTAssertTrue(codes(findings(date, [shortGap], settings)).contains(.continuousWork))
        let realBreak = day(date, [work(t(7), t(14), breaks: [(t(12), t(12, 15))])])
        XCTAssertFalse(codes(findings(date, [realBreak], settings)).contains(.continuousWork))
        // A gap of 15 minutes between two entries is a break as well.
        let twoEntries = day(date, [work(t(7), t(12)), work(t(12, 15), t(14))])
        XCTAssertFalse(codes(findings(date, [twoEntries], settings)).contains(.continuousWork))
    }

    func testUnpositionedBreakWarning() {
        let date = LocalDate(2027, 6, 7)
        let plain = TimeEntry(kind: .work, startSeconds: t(8), endSeconds: t(16, 30), breakSeconds: 1800)
        let result = findings(date, [day(date, [plain])], settings())
        XCTAssertTrue(result.contains(Finding(code: .breaksUnpositioned, severity: .warning, date: date)))
        XCTAssertFalse(codes(result).contains(.continuousWork))
        XCTAssertFalse(codes(result).contains(.breakTotal))
    }

    func testRunningBlockRaisesNoFindings() {
        let date = LocalDate(2027, 6, 8)
        let running = TimeEntry(kind: .work, startSeconds: t(6))
        let days = [day(date.adding(days: -1), [work(t(14), t(22))]), day(date, [running])]
        let result = codes(findings(date, days, settings(), now: Timeline.instant(t(18), on: date, zone: berlin)))
        for code in [FindingCode.maxDaily, .longDay, .breakTotal, .continuousWork, .restPeriod] {
            XCTAssertFalse(result.contains(code), "\(code)")
        }
    }

    func testMissingRecordAndLateEntry() {
        let settings = settings()
        let friday = LocalDate(2027, 6, 11)
        XCTAssertEqual(findings(friday, [], settings, now: noon(LocalDate(2027, 6, 14))),
                       [Finding(code: .missingRecord, severity: .warning, date: friday)])
        // Not yet past, a holiday or a day without target: no missing record.
        XCTAssertTrue(findings(friday, [], settings, now: noon(friday)).isEmpty)
        XCTAssertTrue(findings(LocalDate(2027, 5, 27), [], settings).isEmpty)
        XCTAssertTrue(findings(LocalDate(2027, 6, 12), [], settings).isEmpty)

        let thursday = LocalDate(2027, 6, 10)
        var entry = work(t(8), t(12))
        entry.details?.recordedAt = Timeline.instant(t(9), on: friday, zone: berlin)
        XCTAssertEqual(findings(thursday, [day(thursday, [entry])], settings),
                       [Finding(code: .lateEntry, severity: .hint, date: thursday)])
        entry.details?.recordedAt = Timeline.instant(t(20), on: thursday, zone: berlin)
        XCTAssertTrue(findings(thursday, [day(thursday, [entry])], settings).isEmpty)
    }

    func testTravelQuestion() {
        let date = LocalDate(2027, 6, 7)
        let long = day(date, [work(t(6), t(21, 30), breaks: [(t(12), t(12, 45))])])
        XCTAssertTrue(codes(findings(date, [long], settings())).contains(.travelQuestion))
        XCTAssertFalse(codes(findings(date, [long], settings { $0.askForTravel = .never })).contains(.travelQuestion))

        var answered = long
        answered.review = DayReview(travelAnswered: true)
        XCTAssertFalse(codes(findings(date, [answered], settings())).contains(.travelQuestion))

        // `.always` asks on every travel-free working day until answered.
        let normal = day(date, [work(t(8), t(12))])
        XCTAssertFalse(codes(findings(date, [normal], settings())).contains(.travelQuestion))
        XCTAssertTrue(codes(findings(date, [normal], settings { $0.askForTravel = .always })).contains(.travelQuestion))
    }

    /// W4-B2: a missing break on a plain one-place day is a break violation, not a travel question.
    /// Toki asks about travel when the day may contain travel: over 10 h, several places or zones, a
    /// gap between blocks, a block across zones, or Sunday/holiday work.
    func testTravelQuestionOnlyWhenTravelIsPlausible() {
        let date = LocalDate(2027, 6, 8)
        let office = day(date, [work(t(8), t(16, 30))])
        XCTAssertTrue(codes(findings(date, [office], settings())).contains(.breakTotal))
        XCTAssertFalse(codes(findings(date, [office], settings())).contains(.travelQuestion))

        var places = [work(t(7), t(11)), work(t(11), t(15, 30))]
        places[0].details?.place = "Büro"
        places[1].details?.place = "Kunde"
        XCTAssertTrue(codes(findings(date, [day(date, places)], settings())).contains(.travelQuestion), "two places")
        let gap = day(date, [work(t(7), t(11)), work(t(11, 10), t(15, 30))])
        XCTAssertTrue(codes(findings(date, [gap], settings())).contains(.travelQuestion), "a gap: maybe a drive")
        var abroad = work(t(10), t(15))
        abroad.details?.startZoneID = "Asia/Dubai"
        abroad.details?.endZoneID = "Europe/Berlin"
        XCTAssertTrue(codes(findings(date, [day(date, [abroad])], settings())).contains(.travelQuestion), "zone change")
    }

    func testAccountLimits() {
        let settings = settings(from: LocalDate(2027, 6, 1),
                                opening: OpeningBalance(date: LocalDate(2027, 5, 31), seconds: t(118))) {
            $0.upperLimitSeconds = t(120)
        }
        // Each day: 10:00 legal work against a target of 8:15 = +1:45.
        let days = (1...3).map { day(LocalDate(2027, 6, $0), [work(t(7), t(17, 45), breaks: [(t(12), t(12, 45))])]) }
        let result = ComplianceCheck.period(LocalDate(2027, 6, 1)...LocalDate(2027, 6, 3), days: index(days),
                                            settings: settings, homeZone: berlin, now: noon(LocalDate(2027, 6, 4)))
        XCTAssertEqual(result.filter { $0.code == .accountUpper },
                       [Finding(code: .accountUpper, severity: .warning, date: LocalDate(2027, 6, 2),
                                seconds: t(121, 30))])
    }

    // MARK: Remaining codes

    func testAccountLowerLimit() {
        let settings = settings(from: LocalDate(2027, 6, 1),
                                opening: OpeningBalance(date: LocalDate(2027, 5, 31), seconds: -t(19))) {
            $0.lowerLimitSeconds = -t(20)
        }
        // Tuesday 4:15 of 8:15 = −4:00.
        let days = [day(LocalDate(2027, 6, 1), [work(t(8), t(12, 15))])]
        XCTAssertEqual(findings(LocalDate(2027, 6, 1), days, settings, now: noon(LocalDate(2027, 6, 2)))
                        .filter { $0.code == .accountLower }.map(\.seconds), [-t(23)])
    }

    func testDailyLimitsAndBreaks() {
        let settings = settings()
        let date = LocalDate(2027, 6, 7)
        let nine = day(date, [work(t(8), t(17, 30), breaks: [(t(12), t(12, 30))])])
        let result = findings(date, [nine], settings)
        XCTAssertEqual(result.filter { $0.code == .longDay }.map(\.seconds), [t(9)])
        XCTAssertFalse(codes(result).contains(.breakTotal))

        let ninePlus = day(date, [work(t(8), t(17, 45), breaks: [(t(12), t(12, 30))])])
        XCTAssertEqual(findings(date, [ninePlus], settings).filter { $0.code == .breakTotal },
                       [Finding(code: .breakTotal, severity: .violation, date: date, seconds: 1800)])
        // Two 15-minute parts count, a 10-minute part does not.
        let parts = day(date, [work(t(8), t(15), breaks: [(t(10), t(10, 10)), (t(12), t(12, 15))])])
        XCTAssertTrue(codes(findings(date, [parts], settings)).contains(.breakTotal))
    }

    func testOverlap() {
        let date = LocalDate(2027, 6, 7)
        let days = [day(date, [work(t(8), t(12)), work(t(11), t(13))])]
        XCTAssertEqual(findings(date, days, settings()).filter { $0.code == .overlap },
                       [Finding(code: .overlap, severity: .warning, date: date, seconds: 3600)])
    }

    func testUnconfirmedAutomaticEntry() {
        let date = LocalDate(2027, 6, 7)
        var entry = work(t(8), t(12))
        entry.origin = EntryOrigin(source: .template, uncertain: [])
        XCTAssertEqual(findings(date, [day(date, [entry])], settings()),
                       [Finding(code: .unconfirmed, severity: .warning, date: date)])
        entry.origin?.confirmedAt = noon(date)
        XCTAssertTrue(findings(date, [day(date, [entry])], settings()).isEmpty)
    }

    func testAutoBreakUnconfirmed() {
        let date = LocalDate(2027, 6, 7)
        var entry = work(t(8), t(15))
        entry.setBreaks([BreakInterval(startSeconds: t(12), endSeconds: t(12, 30), isAutomatic: true, confirmed: false)])
        XCTAssertEqual(findings(date, [day(date, [entry])], settings()),
                       [Finding(code: .autoBreakUnconfirmed, severity: .hint, date: date)])
        entry.setBreaks([BreakInterval(startSeconds: t(12), endSeconds: t(12, 30), isAutomatic: true, confirmed: true)])
        XCTAssertTrue(findings(date, [day(date, [entry])], settings()).isEmpty)
    }

    func testGapUnconfirmed() {
        let date = LocalDate(2027, 6, 7)
        var entry = work(t(8), t(12))
        entry.details?.gaps = [StayGap(startSeconds: t(10), endSeconds: t(10, 20))]
        XCTAssertEqual(findings(date, [day(date, [entry])], settings()),
                       [Finding(code: .gapUnconfirmed, severity: .hint, date: date)])
        entry.details?.gaps = [StayGap(startSeconds: t(10), endSeconds: t(10, 15)),
                               StayGap(startSeconds: t(11), endSeconds: t(11, 30), answer: .work)]
        XCTAssertTrue(findings(date, [day(date, [entry])], settings()).isEmpty)
    }

    func testAmbiguousTime() {
        // 31.10.2027: clocks go back in Germany, 02:30 exists twice.
        let date = LocalDate(2027, 10, 31)
        let days = [day(date, [work(t(2, 30), t(5))], review: DayReview(workBasis: "Störungseinsatz"))]
        XCTAssertTrue(codes(findings(date, days, settings())).contains(.ambiguousTime))
        let clear = [day(date, [work(t(4), t(5))], review: DayReview(workBasis: "Störungseinsatz"))]
        XCTAssertFalse(codes(findings(date, clear, settings())).contains(.ambiguousTime))
    }

    func testForeignWork() {
        let date = LocalDate(2027, 6, 7)
        XCTAssertEqual(findings(date, [day(date, [work(t(8), t(12), zone: dubai)])], settings()),
                       [Finding(code: .foreignWork, severity: .hint, date: date)])
        XCTAssertTrue(findings(date, [day(date, [work(t(8), t(12), zone: "Europe/Berlin")])], settings()).isEmpty)
        // Same offset as Germany: treated as inside (kept simple).
        XCTAssertTrue(findings(date, [day(date, [work(t(8), t(12), zone: "Europe/Vienna")])], settings()).isEmpty)
    }

    func testSundayAndHolidayWorkNeedLegalBasis() {
        let sunday = LocalDate(2027, 6, 6)
        XCTAssertEqual(findings(sunday, [day(sunday, [work(t(9), t(10))])], settings { $0.askForTravel = .never }),
                       [Finding(code: .sundayWork, severity: .hint, date: sunday, seconds: t(1)),
                        Finding(code: .missingLegalBasis, severity: .warning, date: sunday)])
        let basis = DayReview(workBasis: "Störungseinsatz")
        XCTAssertEqual(codes(findings(sunday, [day(sunday, [work(t(9), t(10))], review: basis)],
                                      settings { $0.askForTravel = .never })), [.sundayWork])

        let holiday = LocalDate(2027, 5, 27)
        XCTAssertEqual(codes(findings(holiday, [day(holiday, [work(t(9), t(10))])], settings { $0.askForTravel = .never })),
                       [.holidayWork, .missingLegalBasis])
    }

    func testTravelFatigue() {
        let first = LocalDate(2027, 6, 7), second = LocalDate(2027, 6, 8)
        let travel = ReferenceMonth.travel(t(8), t(18), zone: "Europe/Berlin", endZone: "Europe/Berlin", place: "Kunde")
        let early = [day(first, [travel]), day(second, [work(t(4), t(8))])]
        XCTAssertEqual(findings(first, early, settings()).filter { $0.code == .travelFatigue },
                       [Finding(code: .travelFatigue, severity: .hint, date: first, seconds: t(10), relatedDate: second)])
        let rested = [day(first, [travel]), day(second, [work(t(5), t(8))])]
        XCTAssertFalse(codes(findings(first, rested, settings())).contains(.travelFatigue))
    }

    /// Mon–Fri 10:00 legal work from 04.01.2027 on (no entries on holidays), free Saturdays.
    private func heavyWeeks(through end: LocalDate, perDay: Int = 36000) -> [DayRecord] {
        var days: [DayRecord] = []
        var date = LocalDate(2027, 1, 4)
        let holidays = Holidays.dates(year: 2027, region: .bavaria)
        while date <= end {
            if !date.isWeekend && holidays[date] == nil {
                days.append(day(date, [work(t(7), t(7) + perDay + t(0, 45), breaks: [(t(12), t(12, 45))])]))
            }
            date = date.adding(days: 1)
        }
        return days
    }

    func testAverage24Weeks() {
        let settings = settings(from: LocalDate(2027, 1, 4)) { $0.askForTravel = .never }
        // 24 weeks after 04.01. end on 20.06.; Monday 21.06. has a full reference period.
        let full = LocalDate(2027, 6, 21)
        let days = heavyWeeks(through: full)
        let average = findings(full, days, settings).filter { $0.code == .average24Weeks }
        XCTAssertEqual(average.map(\.severity), [.warning])
        XCTAssertGreaterThan(average.first?.seconds ?? 0, t(8))

        let early = LocalDate(2027, 2, 1)
        XCTAssertEqual(findings(early, days, settings).filter { $0.code == .average24Weeks }.map(\.severity), [.hint])

        let normal = heavyWeeks(through: full, perDay: t(8))
        XCTAssertFalse(codes(findings(full, normal, settings)).contains(.average24Weeks))
    }

    func testAverageExcludesMissingRecords() {
        let settings = settings(from: LocalDate(2027, 1, 4)) { $0.askForTravel = .never }
        let full = LocalDate(2027, 6, 21)
        // Mon–Thu 10:30, Fridays never recorded: 42 h over Mon–Thu + Saturday = 8:24 per Werktag;
        // counting the missing Fridays as zero would give 7:00.
        let noFridays = heavyWeeks(through: full, perDay: t(10, 30)).filter { $0.date.weekday != 6 }
        let average = findings(full, noFridays, settings).filter { $0.code == .average24Weeks }
        XCTAssertEqual(average.map(\.severity), [.warning])
    }

    func testFreeSundays() {
        let settings = settings { $0.askForTravel = .never }
        var sundays: [LocalDate] = []
        var date = LocalDate(2027, 1, 3)
        while date.year == 2027 { sundays.append(date); date = date.adding(days: 7) }
        XCTAssertEqual(sundays.count, 52)
        let basis = DayReview(workBasis: "Störungseinsatz")
        let days = sundays.map { day($0, [work(t(9), t(10))], review: basis) }
        let result = ComplianceCheck.period(LocalDate(2027, 1, 1)...LocalDate(2027, 12, 31), days: index(days),
                                            settings: settings, homeZone: berlin, now: noon(LocalDate(2028, 1, 3)))
        // The 38th worked Sunday leaves 14 possible free Sundays.
        XCTAssertEqual(result.filter { $0.code == .freeSundays },
                       [Finding(code: .freeSundays, severity: .warning, date: sundays[37])])
    }

    func testUndocumentedDayHasNoFindings() {
        let date = LocalDate(2026, 12, 7)
        XCTAssertTrue(findings(date, [day(date, [work(t(6), t(20))])], settings()).isEmpty)
    }
}
