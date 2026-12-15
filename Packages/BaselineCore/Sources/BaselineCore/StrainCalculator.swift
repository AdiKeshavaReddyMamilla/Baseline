import Foundation

/// Cardiovascular load, from heart rate alone.
///
/// Load is Banister's training impulse (TRIMP): each minute counts by how far heart
/// rate sits into the heart-rate reserve, weighted exponentially so hard minutes count
/// far more than easy ones. The day's TRIMP is then mapped onto a 0–21 scale that
/// flattens near the top, so going from 18 to 19 takes much more work than 8 to 9.
public struct StrainCalculator: Sendable {
    public var profile: Profile
    public var restingHR: Double

    /// Minutes below this share of heart-rate reserve are everyday life, not load.
    public static let reserveFloor = 0.3
    /// TRIMP at which strain reaches about 63% of the scale.
    public static let scaleConstant = 120.0
    public static let maximumStrain = 21.0
    /// A sample never stands in for more than this much time.
    public static let maximumGap: TimeInterval = 10 * 60
    /// Zone lower bounds as a share of maximum heart rate.
    public static let zoneBounds: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9]

    public init(profile: Profile, restingHR: Double) {
        self.profile = profile
        self.restingHR = restingHR
    }

    public struct Load: Sendable, Hashable {
        public var trimp: Double
        public var zoneMinutes: [Double]
        public var averageHR: Double?
        public var maxHR: Double?
    }

    /// Integrates heart rate between `start` and `end`.
    public func load(samples: [HeartRateSample], from start: Date, to end: Date) -> Load {
        let sorted = samples
            .filter { $0.date >= start && $0.date < end && $0.bpm > 20 && $0.bpm < 250 }
            .sorted { $0.date < $1.date }
        var trimp = 0.0
        var zones = Array(repeating: 0.0, count: Self.zoneBounds.count)
        var weightedSum = 0.0
        var totalSeconds = 0.0
        let (a, b) = coefficients
        let maxHR = profile.maxHR
        let reserve = max(1, maxHR - restingHR)

        for (index, sample) in sorted.enumerated() {
            let next = index + 1 < sorted.count ? sorted[index + 1].date : end
            let seconds = min(next.timeIntervalSince(sample.date), Self.maximumGap, end.timeIntervalSince(sample.date))
            guard seconds > 0 else { continue }
            let minutes = seconds / 60
            weightedSum += sample.bpm * seconds
            totalSeconds += seconds

            let fraction = Stats.clamp((sample.bpm - restingHR) / reserve, 0...1)
            if fraction >= Self.reserveFloor {
                trimp += minutes * fraction * a * exp(b * fraction)
            }
            let ofMax = sample.bpm / maxHR
            if let zone = Self.zoneBounds.lastIndex(where: { ofMax >= $0 }) {
                zones[zone] += minutes
            }
        }

        return Load(
            trimp: trimp,
            zoneMinutes: zones,
            averageHR: totalSeconds > 0 ? weightedSum / totalSeconds : nil,
            maxHR: sorted.map(\.bpm).max()
        )
    }

    /// Banister's sex-specific weighting.
    private var coefficients: (Double, Double) {
        switch profile.sex {
        case .male: (0.64, 1.92)
        case .female: (0.86, 1.67)
        case .other: (0.75, 1.80)
        }
    }

    public static func strain(fromTRIMP trimp: Double) -> Double {
        guard trimp > 0 else { return 0 }
        return maximumStrain * (1 - exp(-trimp / scaleConstant))
    }

    /// The range of strain that suits a recovery score: low recovery points to a light
    /// day, high recovery to a day that can take real load.
    public static func target(forRecovery recovery: Double) -> ClosedRange<Double> {
        let centre = 6 + Stats.clamp(recovery, 0...100) / 100 * 11
        return max(0, centre - 1.5)...min(maximumStrain, centre + 1.5)
    }
}

public enum StrainLevel: String, Sendable, Codable {
    case light, moderate, high, allOut

    public init(strain: Double) {
        switch strain {
        case ..<10: self = .light
        case ..<14: self = .moderate
        case ..<18: self = .high
        default: self = .allOut
        }
    }

    public var label: String {
        switch self {
        case .light: "Light"
        case .moderate: "Moderate"
        case .high: "High"
        case .allOut: "All out"
        }
    }
}
