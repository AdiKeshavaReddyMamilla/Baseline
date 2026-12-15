import Foundation

// MARK: - Raw inputs (what HealthKit gives us, reduced to plain values)

/// One heart-rate reading.
public struct HeartRateSample: Sendable, Hashable, Codable {
    public var date: Date
    public var bpm: Double

    public init(date: Date, bpm: Double) {
        self.date = date
        self.bpm = bpm
    }
}

/// The sleep stages Apple Health reports.
public enum SleepStage: String, Sendable, Codable, CaseIterable {
    case inBed
    case awake
    case core
    case deep
    case rem
    case asleepUnspecified

    public var isAsleep: Bool {
        switch self {
        case .core, .deep, .rem, .asleepUnspecified: true
        case .inBed, .awake: false
        }
    }
}

/// One contiguous block of a single sleep stage, from one source (a watch, a phone, a ring).
public struct SleepSegment: Sendable, Hashable, Codable {
    public var start: Date
    public var end: Date
    public var stage: SleepStage
    /// Identifies the device or app that wrote the segment, so overlapping sources are not double-counted.
    public var source: String

    public init(start: Date, end: Date, stage: SleepStage, source: String) {
        self.start = start
        self.end = end
        self.stage = stage
        self.source = source
    }

    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// A workout as recorded in Apple Health.
public struct WorkoutInput: Sendable, Hashable, Codable {
    public var id: UUID
    public var activityName: String
    public var symbolName: String
    public var start: Date
    public var end: Date
    public var activeEnergyKcal: Double?
    public var distanceMeters: Double?

    public init(id: UUID, activityName: String, symbolName: String, start: Date, end: Date,
                activeEnergyKcal: Double? = nil, distanceMeters: Double? = nil) {
        self.id = id
        self.activityName = activityName
        self.symbolName = symbolName
        self.start = start
        self.end = end
        self.activeEnergyKcal = activeEnergyKcal
        self.distanceMeters = distanceMeters
    }

    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// Everything measured for one calendar day. Missing measurements stay nil.
public struct DayInputs: Sendable, Hashable, Codable {
    /// Start of the calendar day in the user's time zone.
    public var day: Date
    /// HRV (SDNN, milliseconds) measured during the night that ended this morning.
    public var overnightHRV: Double?
    /// Apple's resting heart rate for the day, in beats per minute.
    public var restingHR: Double?
    /// Breaths per minute during sleep.
    public var respiratoryRate: Double?
    /// Blood oxygen during sleep, 0...1.
    public var oxygenSaturation: Double?
    /// Sleeping wrist temperature, in °C.
    public var wristTemperature: Double?
    /// The main sleep that ended this morning.
    public var sleep: NightSleep?
    /// Sleep outside the main sleep (naps) during this day, in seconds.
    public var napDuration: TimeInterval
    /// Banister training impulse accumulated during the day (see `StrainCalculator`).
    public var trimp: Double
    /// Minutes spent in each heart-rate zone, index 0 = zone 1.
    public var zoneMinutes: [Double]
    public var activeEnergyKcal: Double?
    public var steps: Double?
    public var workouts: [WorkoutSummary]

    public init(day: Date, overnightHRV: Double? = nil, restingHR: Double? = nil,
                respiratoryRate: Double? = nil, oxygenSaturation: Double? = nil,
                wristTemperature: Double? = nil, sleep: NightSleep? = nil,
                napDuration: TimeInterval = 0, trimp: Double = 0,
                zoneMinutes: [Double] = Array(repeating: 0, count: 5),
                activeEnergyKcal: Double? = nil, steps: Double? = nil,
                workouts: [WorkoutSummary] = []) {
        self.day = day
        self.overnightHRV = overnightHRV
        self.restingHR = restingHR
        self.respiratoryRate = respiratoryRate
        self.oxygenSaturation = oxygenSaturation
        self.wristTemperature = wristTemperature
        self.sleep = sleep
        self.napDuration = napDuration
        self.trimp = trimp
        self.zoneMinutes = zoneMinutes
        self.activeEnergyKcal = activeEnergyKcal
        self.steps = steps
        self.workouts = workouts
    }
}

/// A night of sleep after merging sources and stages.
public struct NightSleep: Sendable, Hashable, Codable {
    public var start: Date
    public var end: Date
    public var source: String
    public var awake: TimeInterval
    public var core: TimeInterval
    public var deep: TimeInterval
    public var rem: TimeInterval
    public var unspecified: TimeInterval
    /// Number of separate awake periods longer than two minutes.
    public var disturbances: Int
    /// Stage blocks, for drawing the hypnogram.
    public var segments: [SleepSegment]

    public init(start: Date, end: Date, source: String, awake: TimeInterval, core: TimeInterval,
                deep: TimeInterval, rem: TimeInterval, unspecified: TimeInterval,
                disturbances: Int, segments: [SleepSegment]) {
        self.start = start
        self.end = end
        self.source = source
        self.awake = awake
        self.core = core
        self.deep = deep
        self.rem = rem
        self.unspecified = unspecified
        self.disturbances = disturbances
        self.segments = segments
    }

    public var asleep: TimeInterval { core + deep + rem + unspecified }
    public var inBed: TimeInterval { max(end.timeIntervalSince(start), asleep + awake) }
    public var efficiency: Double { inBed > 0 ? asleep / inBed : 0 }
    public var hasStages: Bool { core + deep + rem > 0 }
}

/// A workout with its own strain.
public struct WorkoutSummary: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var activityName: String
    public var symbolName: String
    public var start: Date
    public var end: Date
    public var strain: Double
    public var averageHR: Double?
    public var maxHR: Double?
    public var activeEnergyKcal: Double?
    public var distanceMeters: Double?
    public var zoneMinutes: [Double]

    public init(id: UUID, activityName: String, symbolName: String, start: Date, end: Date,
                strain: Double, averageHR: Double?, maxHR: Double?, activeEnergyKcal: Double?,
                distanceMeters: Double?, zoneMinutes: [Double]) {
        self.id = id
        self.activityName = activityName
        self.symbolName = symbolName
        self.start = start
        self.end = end
        self.strain = strain
        self.averageHR = averageHR
        self.maxHR = maxHR
        self.activeEnergyKcal = activeEnergyKcal
        self.distanceMeters = distanceMeters
        self.zoneMinutes = zoneMinutes
    }

    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

// MARK: - Profile

public enum BiologicalSex: String, Sendable, Codable, CaseIterable {
    case female, male, other
}

public struct Profile: Sendable, Hashable, Codable {
    public var age: Int
    public var sex: BiologicalSex
    /// Overrides the age-based estimate when the user knows their real maximum.
    public var maxHROverride: Double?
    /// How much sleep the user needs on a quiet day, in seconds.
    public var baseSleepNeed: TimeInterval

    public init(age: Int = 30, sex: BiologicalSex = .other, maxHROverride: Double? = nil,
                baseSleepNeed: TimeInterval = 7.75 * 3600) {
        self.age = age
        self.sex = sex
        self.maxHROverride = maxHROverride
        self.baseSleepNeed = baseSleepNeed
    }

    /// Tanaka, Monahan & Seals (2001): 208 − 0.7 × age.
    public var maxHR: Double {
        maxHROverride ?? (208 - 0.7 * Double(age))
    }
}

// MARK: - Outputs

public enum RecoveryBand: String, Sendable, Codable {
    case low, moderate, high

    public init(score: Double) {
        switch score {
        case ..<34: self = .low
        case ..<67: self = .moderate
        default: self = .high
        }
    }
}

/// How a metric compares with the user's own recent normal.
public struct BaselineComparison: Sendable, Hashable, Codable {
    public var value: Double
    public var mean: Double
    public var standardDeviation: Double

    public init(value: Double, mean: Double, standardDeviation: Double) {
        self.value = value
        self.mean = mean
        self.standardDeviation = standardDeviation
    }

    public var delta: Double { value - mean }
    public var relativeDelta: Double { mean != 0 ? delta / mean : 0 }
    public var zScore: Double { standardDeviation > 0 ? delta / standardDeviation : 0 }
}

public struct RecoveryResult: Sendable, Hashable, Codable {
    public var score: Double
    public var band: RecoveryBand
    public var hrv: BaselineComparison?
    public var restingHR: BaselineComparison?
    public var respiratoryRate: BaselineComparison?
    public var sleepPerformance: Double?
    /// Share of the final score each input pushed up or down, for the explanation view.
    public var contributions: [Contribution]
    /// True while there are fewer than `RecoveryCalculator.minimumBaselineDays` of history.
    public var isCalibrating: Bool

    public struct Contribution: Sendable, Hashable, Codable {
        public var metric: Metric
        /// Weighted, clamped z-score that went into the composite.
        public var weightedZ: Double
    }

    public enum Metric: String, Sendable, Codable {
        case hrv, restingHR, sleep, respiratoryRate
    }
}

public struct SleepResult: Sendable, Hashable, Codable {
    /// Hours of sleep needed last night, broken down.
    public var need: SleepNeed
    /// Asleep time divided by need, capped at 1.
    public var performance: Double
    /// 0...1, how regular bed and wake times were over the last four nights.
    public var consistency: Double?
}

public struct SleepNeed: Sendable, Hashable, Codable {
    public var base: TimeInterval
    public var fromStrain: TimeInterval
    public var fromDebt: TimeInterval
    public var napCredit: TimeInterval

    public var total: TimeInterval { max(0, base + fromStrain + fromDebt - napCredit) }
}

/// Every score for one day.
public struct DayScores: Sendable, Hashable, Codable {
    public var day: Date
    public var recovery: RecoveryResult?
    public var sleep: SleepResult?
    public var strain: Double
    /// Range of strain that fits today's recovery.
    public var strainTarget: ClosedRange<Double>?
}
