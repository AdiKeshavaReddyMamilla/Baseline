import BaselineCore
import Foundation

/// Plain sentences that explain a score from its inputs.
enum Insight {
    static func recovery(_ r: RecoveryResult) -> String {
        var parts: [String] = []
        if let hrv = r.hrv {
            let pct = Int((abs(hrv.relativeDelta) * 100).rounded())
            parts.append(pct < 3 ? "HRV is at your normal"
                         : "HRV is \(pct)% \(hrv.delta > 0 ? "above" : "below") your 30-day average")
        }
        if let rhr = r.restingHR {
            let d = Int(abs(rhr.delta).rounded())
            parts.append(d == 0 ? "resting heart rate is unchanged"
                         : "resting heart rate is \(d) bpm \(rhr.delta > 0 ? "higher" : "lower")")
        }
        var sentence = parts.joined(separator: " and ")
        if !sentence.isEmpty { sentence = sentence.prefix(1).uppercased() + sentence.dropFirst() + ". " }

        switch r.band {
        case .high: sentence += "Your body is ready for a hard session."
        case .moderate: sentence += "A steady day fits. Keep intensity in the target range."
        case .low: sentence += "Keep it light and prioritise sleep tonight."
        }
        return sentence
    }

    static func sleep(asleep: TimeInterval, need: SleepNeed) -> String {
        let gap = need.total - asleep
        if gap <= 10 * 60 { return "You met your sleep need." }
        return "\(Format.duration(gap)) short of what you needed."
    }
}
