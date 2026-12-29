import UIKit

enum GlassColorSpec {

    // Glass surface for individual keys.
    static func backgroundColor(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(red: 90/255, green: 90/255, blue: 100/255, alpha: 210/255)
            : UIColor(red: 1, green: 1, blue: 1, alpha: 230/255)
    }

    // Background of the whole keyboard body (darker than the keys).
    static func keyboardBackground(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(white: 0.15, alpha: 0.95)
            : UIColor(red: 209/255, green: 213/255, blue: 219/255, alpha: 1)
    }

    static func borderColor(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(white: 1, alpha: 60/255)
            : UIColor(white: 0, alpha: 40/255)
    }

    static func toggleActiveBackground(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(red: 240/255, green: 240/255, blue: 245/255, alpha: 245/255)
            : UIColor(red: 1, green: 1, blue: 1, alpha: 245/255)
    }

    static func pressedBackground(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(red: 140/255, green: 140/255, blue: 155/255, alpha: 230/255)
            : UIColor(red: 200/255, green: 205/255, blue: 215/255, alpha: 235/255)
    }

    static func toggleActiveTextColor() -> UIColor {
        UIColor(red: 20/255, green: 20/255, blue: 24/255, alpha: 1)
    }

    static func selectedCandidateBackground(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(red: 110/255, green: 110/255, blue: 124/255, alpha: 235/255)
            : UIColor(red: 210/255, green: 215/255, blue: 225/255, alpha: 245/255)
    }

    // The roman cursor in the strip: brand amber, #E98A4E.
    static func romanCaretColor() -> UIColor {
        UIColor(red: 0xE9/255, green: 0x8A/255, blue: 0x4E/255, alpha: 1)
    }

    // The voice recorder: its rim, sound wave and stop button share one plain grey, and the
    // square on the stop button is its opposite. The same as Android's.
    static func voiceAccent(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(red: 240/255, green: 240/255, blue: 245/255, alpha: 1)
            : UIColor(red: 28/255, green: 28/255, blue: 30/255, alpha: 1)
    }

    static func voiceStopMark(isDark: Bool) -> UIColor {
        isDark ? UIColor(red: 20/255, green: 20/255, blue: 24/255, alpha: 1) : .white
    }

    // The small muted hint in a key's top-right corner (the digits on Q–P). Android parity.
    static func keyHintTextColor(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(white: 1, alpha: 150/255)
            : UIColor(white: 0, alpha: 140/255)
    }

    static let keyHintFontSize: CGFloat = 10

    static func candidateBorderWidth() -> CGFloat { 1.5 }

    static func blurRadius(scale: CGFloat) -> CGFloat { 12 * scale }

    static func keyCornerRadius(height: CGFloat) -> CGFloat { height * 0.22 }
}

// Keyboard-only (the app's Settings compiles KeyboardAppearance without GlassColorSpec).
extension KeyboardAppearance {
    // iOS draws the backdrop behind a custom keyboard from the host app's appearance, which
    // `overrideUserInterfaceStyle` cannot change. A fixed choice paints its own backdrop;
    // follow-phone keeps the system one (nil = transparent).
    var backdropColor: UIColor? {
        switch self {
        case .system: return nil
        case .light: return GlassColorSpec.keyboardBackground(isDark: false)
        case .dark: return GlassColorSpec.keyboardBackground(isDark: true)
        }
    }
}
