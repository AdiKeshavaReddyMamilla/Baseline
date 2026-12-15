import Foundation

/// Scores a run of days in order, so every day sees the baselines, debt and strain of
/// the days before it.
public struct DayScorer: Sendable {
    public var profile: Profile
    public var calendar: Calendar

    public init(profile: Profile, calendar: Calendar = .current) {
        self.profile = profile
        self.calendar = calendar
    }

    /// `days` may be in any order and may have gaps. Results come back oldest first.
    public func score(_ days: [DayInputs]) -> [DayScores] {
        let sorted = days.sorted { $0.day < $1.day }
        var results: [DayScores] = []
        var needs: [Date: TimeInterval] = [:]
        var byDay: [Date: DayInputs] = [:]
        for day in sorted { byDay[day.day] = day }

        for (index, today) in sorted.enumerated() {
            let windowStart = calendar.date(byAdding: .day, value: -RecoveryCalculator.baselineDays, to: today.day)!
            let window = sorted[..<index].filter { $0.day >= windowStart }
            let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: today.day)!
            let yesterday = byDay[yesterdayDate]

            // Sleep
            var sleepResult: SleepResult?
            if let night = today.sleep {
                let previous = (1...SleepCoach.debtNights).reversed().compactMap { offset -> SleepCoach.PreviousNight? in
                    let date = calendar.date(byAdding: .day, value: -offset, to: today.day)!
                    guard let need = needs[date] else { return nil }
                    return .init(need: need, asleep: byDay[date]?.sleep?.asleep)
                }
                let need = SleepCoach.need(
                    profile: profile,
                    yesterdayStrain: yesterday.map { StrainCalculator.strain(fromTRIMP: $0.trimp) },
                    yesterdayNaps: yesterday?.napDuration ?? 0,
                    previousNights: previous
                )
                needs[today.day] = need.total
                let recentNights = (window.suffix(3).compactMap(\.sleep)) + [night]
                sleepResult = SleepResult(
                    need: need,
                    performance: SleepCoach.performance(asleep: night.asleep, need: need),
                    consistency: SleepCoach.consistency(nights: recentNights, calendar: calendar)
                )
            } else {
                needs[today.day] = profile.baseSleepNeed
            }

            // Recovery
            let history = RecoveryCalculator.History(
                hrv: window.compactMap(\.overnightHRV),
                restingHR: window.compactMap(\.restingHR),
                respiratoryRate: window.compactMap(\.respiratoryRate)
            )
            let recovery = RecoveryCalculator.calculate(today: today, history: history,
                                                        sleepPerformance: sleepResult?.performance)

            results.append(DayScores(
                day: today.day,
                recovery: recovery,
                sleep: sleepResult,
                strain: StrainCalculator.strain(fromTRIMP: today.trimp),
                strainTarget: recovery.map { StrainCalculator.target(forRecovery: $0.score) }
            ))
        }
        return results
    }
}
