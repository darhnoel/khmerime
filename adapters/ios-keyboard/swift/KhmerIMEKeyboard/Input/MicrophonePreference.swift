import Foundation

// MicrophonePreference
// ====================
// Whether the person allowed the microphone when the app asked (default: not yet). Stored in the
// shared App Group UserDefaults suite: the app writes it after asking, the keyboard, which cannot
// ask, reads it to know whether to open the app first. iOS keeps the real permission; this copy is
// stale after a change in the phone's Settings, which the keyboard then hears from the recognizer.

struct MicrophonePreference {

    private static let key = "microphone_allowed"

    private let defaults: UserDefaults

    // `defaults` is injectable for tests; production uses the shared App Group suite.
    init(defaults: UserDefaults = UserDefaults(suiteName: SmartModePreference.suiteName) ?? .standard) {
        self.defaults = defaults
    }

    var isAllowed: Bool { defaults.bool(forKey: Self.key) }

    func set(allowed: Bool) { defaults.set(allowed, forKey: Self.key) }
}
