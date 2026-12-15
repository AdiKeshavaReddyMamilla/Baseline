import Foundation

enum Stats {
    static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// Sample standard deviation.
    static func standardDeviation(_ values: [Double]) -> Double? {
        guard values.count > 1, let m = mean(values) else { return nil }
        let variance = values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count - 1)
        return variance.squareRoot()
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    static func clamp<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// A rolling "your normal" for one metric.
public struct Baseline: Sendable, Hashable {
    public var mean: Double
    public var standardDeviation: Double
    public var sampleCount: Int

    /// Builds a baseline from recent values. The deviation has a floor so a run of
    /// unusually similar days does not turn tiny changes into huge swings.
    public init?(values: [Double], minimumCount: Int, relativeSDFloor: Double) {
        guard values.count >= minimumCount, let m = Stats.mean(values) else { return nil }
        let sd = Stats.standardDeviation(values) ?? 0
        self.mean = m
        self.standardDeviation = max(sd, abs(m) * relativeSDFloor)
        self.sampleCount = values.count
    }

    public func compare(_ value: Double) -> BaselineComparison {
        BaselineComparison(value: value, mean: mean, standardDeviation: standardDeviation)
    }
}
