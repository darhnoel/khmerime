import Foundation

// IdleToolSpec
// ============
// The tools in the idle pill: 🌐 next keyboard, ◐ appearance, ⚙ settings and ✎ saved words,
// in that order. The pill sits on the first row of the idle Khmer keyboard and fills the one
// English row between words, so the globe is there whenever no word is being typed. A build with
// voice typing adds the microphone at the end. Icons are SF Symbols; the appearance icon follows
// the saved look. The labels are the strings the app already ships.
// Mirrors the Android IdleToolSpec.

enum IdleTool: CaseIterable {
    case globe, appearance, settings, savedWords, voice
}

enum IdleToolSpec {
    static func tools(voice: Bool) -> [IdleTool] {
        voice ? IdleTool.allCases : IdleTool.allCases.filter { $0 != .voice }
    }

    static func symbolName(_ tool: IdleTool, appearance: KeyboardAppearance) -> String {
        switch tool {
        case .globe: return "globe"
        case .appearance:
            switch appearance {
            case .system: return "circle.lefthalf.filled"
            case .light: return "sun.max"
            case .dark: return "moon"
            }
        case .settings: return "gearshape"
        case .savedWords: return "pencil"
        case .voice: return "mic"
        }
    }

    static func accessibilityLabel(_ tool: IdleTool) -> String {
        switch tool {
        case .globe: return "Next Keyboard"
        case .appearance: return "រូបរាង"
        case .settings: return "ការកំណត់"
        case .savedWords: return "ពាក្យរក្សាទុក"
        case .voice: return VoiceCopy.start
        }
    }
}
