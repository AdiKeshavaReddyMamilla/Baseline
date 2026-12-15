import BaselineCore
import Foundation

/// The user's profile, stored on device.
struct ProfileStore {
    private let defaults = UserDefaults.standard
    private let key = "profile.v1"

    func load() -> Profile? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Profile.self, from: data)
    }

    func save(_ profile: Profile) {
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: key)
        }
    }
}
