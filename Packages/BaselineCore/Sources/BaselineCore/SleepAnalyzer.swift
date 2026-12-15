import Foundation

/// Turns raw sleep segments, possibly from several sources at once, into one night.
public enum SleepAnalyzer {
    /// Segments further apart than this belong to different sleeps.
    public static let sessionGap: TimeInterval = 60 * 60
    /// Awake periods shorter than this are not counted as disturbances.
    public static let disturbanceThreshold: TimeInterval = 2 * 60

    public struct Result: Sendable, Hashable {
        public var main: NightSleep?
        public var napDuration: TimeInterval
    }

    /// Finds the main sleep that belongs to `day` and any naps taken during it.
    ///
    /// A sleep belongs to the day on which it ends, if it ends between 18:00 the evening
    /// before and 18:00 on the day. Pass segments covering at least that window.
    public static func analyze(segments: [SleepSegment], day: Date, calendar: Calendar) -> Result {
        guard let windowEnd = calendar.date(byAdding: .hour, value: 18, to: day),
              let windowStart = calendar.date(byAdding: .hour, value: -24, to: windowEnd) else {
            return Result(main: nil, napDuration: 0)
        }

        guard let source = preferredSource(in: segments) else {
            return Result(main: nil, napDuration: 0)
        }
        let own = segments.filter { $0.source == source }
        let nights = sessions(from: own)
            .map { night(from: $0, source: source) }
            .filter { $0.end > windowStart && $0.end <= windowEnd && $0.asleep > 0 }

        guard let main = nights.max(by: { $0.asleep < $1.asleep }) else {
            return Result(main: nil, napDuration: 0)
        }
        let naps = nights
            .filter { $0 != main && $0.start >= main.end }
            .reduce(0) { $0 + $1.asleep }
        return Result(main: main, napDuration: naps)
    }

    /// Several apps can record the same night. Counting them all would double the sleep,
    /// so one source is used: the one with sleep stages, then the one with the most sleep.
    static func preferredSource(in segments: [SleepSegment]) -> String? {
        let bySource = Dictionary(grouping: segments, by: \.source)
        return bySource.max { lhs, rhs in
            rank(lhs.value) < rank(rhs.value)
        }?.key
    }

    private static func rank(_ segments: [SleepSegment]) -> (Int, Double) {
        let staged = segments.contains { [.core, .deep, .rem].contains($0.stage) } ? 1 : 0
        let asleep = segments.filter(\.stage.isAsleep).reduce(0) { $0 + $1.duration }
        return (staged, asleep)
    }

    static func sessions(from segments: [SleepSegment]) -> [[SleepSegment]] {
        let sorted = segments.sorted { $0.start < $1.start }
        var result: [[SleepSegment]] = []
        var current: [SleepSegment] = []
        var currentEnd = Date.distantPast
        for segment in sorted {
            if !current.isEmpty, segment.start.timeIntervalSince(currentEnd) > sessionGap {
                result.append(current)
                current = []
            }
            current.append(segment)
            currentEnd = max(currentEnd, segment.end)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Where segments overlap, the most specific stage wins (a deep-sleep block inside an
    /// in-bed block counts as deep sleep).
    private static func priority(_ stage: SleepStage) -> Int {
        switch stage {
        case .deep: 6
        case .rem: 5
        case .core: 4
        case .asleepUnspecified: 3
        case .awake: 2
        case .inBed: 1
        }
    }

    static func night(from segments: [SleepSegment], source: String) -> NightSleep {
        let boundaries = Array(Set(segments.flatMap { [$0.start, $0.end] })).sorted()
        var flattened: [SleepSegment] = []
        for (lower, upper) in zip(boundaries, boundaries.dropFirst()) {
            let covering = segments.filter { $0.start <= lower && $0.end >= upper }
            guard let stage = covering.map(\.stage).max(by: { priority($0) < priority($1) }) else { continue }
            if var last = flattened.last, last.stage == stage, last.end == lower {
                last.end = upper
                flattened[flattened.count - 1] = last
            } else {
                flattened.append(SleepSegment(start: lower, end: upper, stage: stage, source: source))
            }
        }

        var totals: [SleepStage: TimeInterval] = [:]
        for segment in flattened { totals[segment.stage, default: 0] += segment.duration }

        let firstAsleep = flattened.firstIndex { $0.stage.isAsleep }
        let lastAsleep = flattened.lastIndex { $0.stage.isAsleep }
        var disturbances = 0
        if let firstAsleep, let lastAsleep, firstAsleep < lastAsleep {
            disturbances = flattened[firstAsleep...lastAsleep].filter {
                $0.stage == .awake && $0.duration >= disturbanceThreshold
            }.count
        }

        return NightSleep(
            start: flattened.first?.start ?? segments.first?.start ?? .distantPast,
            end: flattened.last?.end ?? segments.last?.end ?? .distantPast,
            source: source,
            awake: totals[.awake, default: 0],
            core: totals[.core, default: 0],
            deep: totals[.deep, default: 0],
            rem: totals[.rem, default: 0],
            unspecified: totals[.asleepUnspecified, default: 0],
            disturbances: disturbances,
            segments: flattened
        )
    }
}
