import UIKit

// KeyboardAppearancePreference
// ============================
// The user's light/dark choice for the keyboard: follow the phone (default), always light, or
// always dark. Stored in the shared App Group suite like SmartModePreference: the app's Settings
// writes it, the keyboard extension reads it each time it appears. Mirrors the Android
// KeyboardAppearancePreference.

enum KeyboardAppearance: String {
    case system, light, dark

    // What the keyboard view controller sets as `overrideUserInterfaceStyle`.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    // What a ◐ tap switches to: follow phone, light, dark, and round again.
    var next: KeyboardAppearance {
        switch self {
        case .system: return .light
        case .light: return .dark
        case .dark: return .system
        }
    }
}

struct KeyboardAppearancePreference {

    private static let key = "keyboard_appearance"

    private let defaults: UserDefaults

    // `defaults` is injectable for tests; production uses the shared App Group suite.
    init(defaults: UserDefaults = UserDefaults(suiteName: SmartModePreference.suiteName) ?? .standard) {
        self.defaults = defaults
    }

    // A missing value, or one written by a newer version, follows the phone.
    var appearance: KeyboardAppearance {
        defaults.string(forKey: KeyboardAppearancePreference.key).flatMap(KeyboardAppearance.init(rawValue:)) ?? .system
    }

    func set(_ appearance: KeyboardAppearance) {
        defaults.set(appearance.rawValue, forKey: KeyboardAppearancePreference.key)
    }
}
