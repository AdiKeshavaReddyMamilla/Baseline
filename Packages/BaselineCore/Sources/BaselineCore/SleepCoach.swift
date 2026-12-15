import Foundation

/// Sleep need, sleep performance and consistency.
///
/// Need = the user's base need, plus extra for yesterday's strain, plus a share of the
/// debt built up over the last three nights, minus credit for yesterday's naps.
/// Performance = hours slept / hours needed.
public enum SleepCoach {
    /// Strain above this adds sleep need.
    public static let strainThreshold = 8.0
    /// Extra need per strain point above the threshold.
    public static let needPerStrainPoint: TimeInterval = 0.06 * 3600
    /// Share of the recent average shortfall carried into tonight's need.
    public static let debtCarry = 0.3
    public static let debtNights = 3
    /// A nap repays at most this much need.
    public static let maximumNapCredit: TimeInterval = 1.5 * 3600

    public struct PreviousNight: Sendable {
        public var need: TimeInterval
        public var asleep: TimeInterval?

        public init(need: TimeInterval, asleep: TimeInterval?) {
            self.need = need
            self.asleep = asleep
        }
    }

    public static func need(profile: Profile, yesterdayStrain: Double?, yesterdayNaps: TimeInterval,
                            previousNights: [PreviousNight]) -> SleepNeed {
        let strainExtra = max(0, (yesterdayStrain ?? 0) - strainThreshold) * needPerStrainPoint
        let shortfalls = previousNights.suffix(debtNights).compactMap { night in
            night.asleep.map { max(0, night.need - $0) }
        }
        let debt = (Stats.mean(shortfalls) ?? 0) * debtCarry
        return SleepNeed(base: profile.baseSleepNeed, fromStrain: strainExtra, fromDebt: debt,
                         napCredit: min(yesterdayNaps, maximumNapCredit))
    }

    public static func performance(asleep: TimeInterval, need: SleepNeed) -> Double {
        guard need.total > 0 else { return 1 }
        return Stats.clamp(asleep / need.total, 0...1)
    }

    /// 1 when bed and wake times line up night after night, falling to 0 when they
    /// drift by 90 minutes or more on average.
    public static func consistency(nights: [NightSleep], calendar: Calendar) -> Double? {
        guard nights.count >= 2 else { return nil }
        // Minutes since the previous noon, so 23:30 and 00:30 sit an hour apart.
        func minutes(_ date: Date) -> Double {
            let start = calendar.startOfDay(for: date)
            let fromMidnight = date.timeIntervalSince(start) / 60
            return fromMidnight < 12 * 60 ? fromMidnight + 12 * 60 : fromMidnight - 12 * 60
        }
        guard let bedSD = Stats.standardDeviation(nights.map { minutes($0.start) }),
              let wakeSD = Stats.standardDeviation(nights.map { minutes($0.end) }) else { return nil }
        return Stats.clamp(1 - (bedSD + wakeSD) / 2 / 90, 0...1)
    }
}
