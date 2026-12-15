import XCTest
@testable import BaselineCore

final class StrainTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_700_000_000)

    func samples(bpm: Double, minutes: Int, every seconds: TimeInterval = 60) -> [HeartRateSample] {
        stride(from: 0.0, to: Double(minutes) * 60, by: seconds).map {
            HeartRateSample(date: start.addingTimeInterval($0), bpm: bpm)
        }
    }

    func testRestingDayHasAlmostNoStrain() {
        let calc = StrainCalculator(profile: Profile(age: 30, sex: .male), restingHR: 55)
        let load = calc.load(samples: samples(bpm: 65, minutes: 16 * 60, every: 300),
                             from: start, to: start.addingTimeInterval(86_400))
        XCTAssertEqual(StrainCalculator.strain(fromTRIMP: load.trimp), 0, accuracy: 0.01)
    }

    func testHardHourIsHighStrainButBelowCeiling() {
        let calc = StrainCalculator(profile: Profile(age: 30, sex: .male), restingHR: 55)
        let load = calc.load(samples: samples(bpm: 165, minutes: 60, every: 5),
                             from: start, to: start.addingTimeInterval(3600))
        let strain = StrainCalculator.strain(fromTRIMP: load.trimp)
        XCTAssertGreaterThan(strain, 12)
        XCTAssertLessThan(strain, 21)
        XCTAssertEqual(load.zoneMinutes.reduce(0, +), 60, accuracy: 0.1)
        XCTAssertEqual(load.averageHR ?? 0, 165, accuracy: 0.1)
    }

    func testStrainIsMonotonicAndBounded() {
        var last = -1.0
        for trimp in stride(from: 0.0, through: 2000, by: 25) {
            let s = StrainCalculator.strain(fromTRIMP: trimp)
            XCTAssertGreaterThanOrEqual(s, last)
            XCTAssertLessThanOrEqual(s, 21)
            last = s
        }
    }

    func testGapsDoNotStretchSamples() {
        let calc = StrainCalculator(profile: Profile(age: 30, sex: .male), restingHR: 55)
        let two = [HeartRateSample(date: start, bpm: 170),
                   HeartRateSample(date: start.addingTimeInterval(3 * 3600), bpm: 170)]
        let load = calc.load(samples: two, from: start, to: start.addingTimeInterval(4 * 3600))
        XCTAssertEqual(load.zoneMinutes.reduce(0, +), 20, accuracy: 0.01)
    }

    func testTargetFollowsRecovery() {
        XCTAssertLessThan(StrainCalculator.target(forRecovery: 10).upperBound,
                          StrainCalculator.target(forRecovery: 90).lowerBound)
    }
}

final class SleepTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Phoenix")!
        return c
    }()

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testOverlappingSourcesAreNotDoubleCounted() {
        let watch = [
            SleepSegment(start: at(14, 23), end: at(15, 2), stage: .core, source: "watch"),
            SleepSegment(start: at(15, 2), end: at(15, 3), stage: .deep, source: "watch"),
            SleepSegment(start: at(15, 3), end: at(15, 3, 10), stage: .awake, source: "watch"),
            SleepSegment(start: at(15, 3, 10), end: at(15, 6), stage: .rem, source: "watch"),
        ]
        let phone = [SleepSegment(start: at(14, 22), end: at(15, 7), stage: .inBed, source: "phone")]
        let result = SleepAnalyzer.analyze(segments: watch + phone, day: at(15, 0), calendar: calendar)
        let night = try! XCTUnwrap(result.main)
        XCTAssertEqual(night.source, "watch")
        XCTAssertEqual(night.asleep, 6 * 3600 + 50 * 60, accuracy: 1)
        XCTAssertEqual(night.deep, 3600, accuracy: 1)
        XCTAssertEqual(night.disturbances, 1)
    }

    func testInBedDoesNotHideStages() {
        let segs = [
            SleepSegment(start: at(14, 22), end: at(15, 7), stage: .inBed, source: "watch"),
            SleepSegment(start: at(14, 23), end: at(15, 6), stage: .core, source: "watch"),
        ]
        let night = try! XCTUnwrap(SleepAnalyzer.analyze(segments: segs, day: at(15, 0), calendar: calendar).main)
        XCTAssertEqual(night.core, 7 * 3600, accuracy: 1)
        XCTAssertEqual(night.inBed, 9 * 3600, accuracy: 1)
    }

    func testNapIsSeparateFromMainSleep() {
        let segs = [
            SleepSegment(start: at(14, 23), end: at(15, 6), stage: .core, source: "watch"),
            SleepSegment(start: at(15, 14), end: at(15, 14, 40), stage: .core, source: "watch"),
        ]
        let result = SleepAnalyzer.analyze(segments: segs, day: at(15, 0), calendar: calendar)
        XCTAssertEqual(result.main?.asleep ?? 0, 7 * 3600, accuracy: 1)
        XCTAssertEqual(result.napDuration, 40 * 60, accuracy: 1)
    }

    func testNeedGrowsWithStrainAndDebt() {
        let profile = Profile(baseSleepNeed: 8 * 3600)
        let rested = SleepCoach.need(profile: profile, yesterdayStrain: 6, yesterdayNaps: 0, previousNights: [])
        let tired = SleepCoach.need(profile: profile, yesterdayStrain: 18, yesterdayNaps: 0,
                                    previousNights: [.init(need: 8.0 * 3600, asleep: 5.0 * 3600)])
        XCTAssertEqual(rested.total, 8 * 3600, accuracy: 1)
        XCTAssertGreaterThan(tired.total, rested.total + 3600)
    }

    func testConsistencyAcrossMidnight() {
        let regular = (10...13).map { d in
            NightSleep(start: at(d, 23, 30), end: at(d + 1, 7), source: "w", awake: 0, core: 1,
                       deep: 0, rem: 0, unspecified: 0, disturbances: 0, segments: [])
        }
        let shifted = regular.enumerated().map { i, n in
            var n = n
            n.start = n.start.addingTimeInterval(Double(i % 2) * 3600 * 1.5)
            return n
        }
        let a = try! XCTUnwrap(SleepCoach.consistency(nights: regular, calendar: calendar))
        let b = try! XCTUnwrap(SleepCoach.consistency(nights: shifted, calendar: calendar))
        XCTAssertEqual(a, 1, accuracy: 0.001)
        XCTAssertLessThan(b, a)
    }
}

final class RecoveryTests: XCTestCase {
    func history() -> RecoveryCalculator.History {
        .init(hrv: [48, 52, 50, 55, 47, 51, 49, 53, 50, 52, 46, 54, 50, 51],
              restingHR: [54, 55, 53, 56, 55, 54, 55, 53, 54, 56, 55, 54, 53, 55],
              respiratoryRate: Array(repeating: 14.5, count: 14))
    }

    func testOrdinaryMorningSitsInTheMiddle() {
        let day = DayInputs(day: .now, overnightHRV: 50.5, restingHR: 54.5, respiratoryRate: 14.5)
        let r = try! XCTUnwrap(RecoveryCalculator.calculate(today: day, history: history(), sleepPerformance: 0.85))
        XCTAssertGreaterThan(r.score, 45)
        XCTAssertLessThan(r.score, 75)
        XCTAssertFalse(r.isCalibrating)
    }

    func testHighHRVLowRHRIsGreen() {
        let day = DayInputs(day: .now, overnightHRV: 62, restingHR: 51, respiratoryRate: 14.5)
        let r = try! XCTUnwrap(RecoveryCalculator.calculate(today: day, history: history(), sleepPerformance: 1))
        XCTAssertEqual(r.band, .high)
    }

    func testLowHRVHighRHRPoorSleepIsRed() {
        let day = DayInputs(day: .now, overnightHRV: 36, restingHR: 61, respiratoryRate: 16.5)
        let r = try! XCTUnwrap(RecoveryCalculator.calculate(today: day, history: history(), sleepPerformance: 0.55))
        XCTAssertEqual(r.band, .low)
    }

    func testNoScoreWithoutHistory() {
        let day = DayInputs(day: .now, overnightHRV: 50, restingHR: 55)
        XCTAssertNil(RecoveryCalculator.calculate(today: day, history: .init(), sleepPerformance: nil))
    }
}

final class ScorerTests: XCTestCase {
    func testScoresAMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let first = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let days = (0..<30).map { i -> DayInputs in
            let day = calendar.date(byAdding: .day, value: i, to: first)!
            let night = NightSleep(start: day.addingTimeInterval(-3600), end: day.addingTimeInterval(7 * 3600),
                                   source: "w", awake: 1800, core: 4 * 3600, deep: 3600, rem: 5400,
                                   unspecified: 0, disturbances: 2, segments: [])
            return DayInputs(day: day, overnightHRV: 50 + Double(i % 5), restingHR: 55 - Double(i % 3),
                             respiratoryRate: 14.5, sleep: night, trimp: Double(i % 4) * 40)
        }
        let scores = DayScorer(profile: Profile(), calendar: calendar).score(days)
        XCTAssertEqual(scores.count, 30)
        XCTAssertNil(scores[0].recovery)
        XCTAssertNotNil(scores[29].recovery)
        XCTAssertNotNil(scores[29].sleep?.consistency)
        XCTAssertNotNil(scores[29].strainTarget)
    }
}
