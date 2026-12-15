import Foundation

/// How ready the body is for load today, from 1 to 99.
///
/// Each input is compared with the user's own last 30 days and turned into a z-score
/// (how many usual-day-to-day swings away from normal it is). The z-scores are weighted,
/// HRV most, then combined and passed through a logistic curve, so an ordinary morning
/// lands around 60 and only clearly unusual mornings reach the ends of the scale.
public enum RecoveryCalculator {
    public static let baselineDays = 30
    /// Fewer days than this and there is no score at all.
    public static let minimumBaselineDays = 4
    /// Fewer days than this and the score is shown as calibrating.
    public static let settledBaselineDays = 14

    public static let weights: [RecoveryResult.Metric: Double] = [
        .hrv: 0.5, .restingHR: 0.2, .sleep: 0.2, .respiratoryRate: 0.1,
    ]

    /// Sleep performance that counts as a normal night.
    static let expectedSleepPerformance = 0.85

    public struct History: Sendable {
        public var hrv: [Double] = []
        public var restingHR: [Double] = []
        public var respiratoryRate: [Double] = []

        public init(hrv: [Double] = [], restingHR: [Double] = [], respiratoryRate: [Double] = []) {
            self.hrv = hrv
            self.restingHR = restingHR
            self.respiratoryRate = respiratoryRate
        }
    }

    public static func calculate(today: DayInputs, history: History, sleepPerformance: Double?) -> RecoveryResult? {
        // HRV is log-normal, so it is compared on a log scale.
        let hrvLog = Baseline(values: history.hrv.filter { $0 > 0 }.map(log),
                              minimumCount: minimumBaselineDays, relativeSDFloor: 0.03)
        let hrvLinear = Baseline(values: history.hrv, minimumCount: minimumBaselineDays, relativeSDFloor: 0.05)
        let rhr = Baseline(values: history.restingHR, minimumCount: minimumBaselineDays, relativeSDFloor: 0.03)
        let resp = Baseline(values: history.respiratoryRate, minimumCount: minimumBaselineDays, relativeSDFloor: 0.03)

        var parts: [(RecoveryResult.Metric, Double)] = []
        var hrvComparison: BaselineComparison?
        var rhrComparison: BaselineComparison?
        var respComparison: BaselineComparison?

        if let value = today.overnightHRV, value > 0, let hrvLog, let hrvLinear {
            parts.append((.hrv, hrvLog.compare(log(value)).zScore))
            hrvComparison = hrvLinear.compare(value)
        }
        if let value = today.restingHR, let rhr {
            let comparison = rhr.compare(value)
            parts.append((.restingHR, -comparison.zScore))
            rhrComparison = comparison
        }
        // Without at least one cardiac signal there is nothing to score.
        guard !parts.isEmpty else { return nil }

        if let sleepPerformance {
            let z = (sleepPerformance - expectedSleepPerformance) / 0.1
            parts.append((.sleep, Stats.clamp(z, -3...1.5)))
        }
        if let value = today.respiratoryRate, let resp {
            let comparison = resp.compare(value)
            // Breathing faster or slower than usual both point to strain on the body.
            parts.append((.respiratoryRate, -max(0, abs(comparison.zScore) - 0.5)))
            respComparison = comparison
        }

        let totalWeight = parts.reduce(0) { $0 + weights[$1.0, default: 0] }
        let contributions = parts.map { metric, z in
            RecoveryResult.Contribution(metric: metric,
                                        weightedZ: Stats.clamp(z, -3...3) * weights[metric, default: 0] / totalWeight)
        }
        let composite = contributions.reduce(0) { $0 + $1.weightedZ }
        let score = Stats.clamp(100 / (1 + exp(-1.7 * (composite + 0.3))), 1...99)

        return RecoveryResult(
            score: score,
            band: RecoveryBand(score: score),
            hrv: hrvComparison,
            restingHR: rhrComparison,
            respiratoryRate: respComparison,
            sleepPerformance: sleepPerformance,
            contributions: contributions,
            isCalibrating: history.hrv.count < settledBaselineDays
        )
    }
}
