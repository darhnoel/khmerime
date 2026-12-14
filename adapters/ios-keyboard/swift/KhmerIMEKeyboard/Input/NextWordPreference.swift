import Foundation

// NextWordPreference
// ==================
// Whether the word row (row 2) of the idle Khmer keyboard offers next words (default on). Off
// leaves that row empty. Stored in the shared App Group UserDefaults suite: the host-app Settings switch
// writes it, the keyboard extension reads it. Mirrors the Android NextWordPreference.

struct NextWordPreference {

    private static let key = "next_word"

    private let defaults: UserDefaults

    // `defaults` is injectable for tests; production uses the shared App Group suite.
    init(defaults: UserDefaults = UserDefaults(suiteName: SmartModePreference.suiteName) ?? .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        defaults.object(forKey: NextWordPreference.key) as? Bool ?? true
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: NextWordPreference.key)
    }
}
