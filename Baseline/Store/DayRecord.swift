import BaselineCore
import Foundation
import SwiftData

/// One day of measured inputs, stored so the app opens instantly and works without
/// re-reading years of Apple Health data. Scores are recomputed from these on load.
@Model
final class DayRecord {
    @Attribute(.unique) var day: Date
    var payload: Data
    var updatedAt: Date

    init(inputs: DayInputs) throws {
        day = inputs.day
        payload = try JSONEncoder().encode(inputs)
        updatedAt = .now
    }

    func inputs() -> DayInputs? {
        try? JSONDecoder().decode(DayInputs.self, from: payload)
    }

    func update(with inputs: DayInputs) throws {
        payload = try JSONEncoder().encode(inputs)
        updatedAt = .now
    }
}
