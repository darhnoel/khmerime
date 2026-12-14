import Foundation

struct QuickAccessItem: Equatable {
    let displayText: String
    let commitText: String
    let accessibilityLabel: String?

    init(_ displayText: String, commitText: String? = nil, accessibilityLabel: String? = nil) {
        self.displayText = displayText
        self.commitText = commitText ?? displayText
        self.accessibilityLabel = accessibilityLabel
    }
}

enum QuickAccessSpec {
    static let digits = "១២៣៤៥៦៧៨៩០".map { QuickAccessItem(String($0)) }

    // The 16 marks carried as long-press hints on the A..L, Z..N and M keys, in key order.
    // `displayText` is the hint glyph and `commitText` the mark a long-press inserts: both are
    // the bare mark, because Apple's Khmer shaper draws the dotted circle under a combining
    // mark. The labels are the Unicode character names, the same as Android's.
    static let keyMarks = [
        QuickAccessItem("។", accessibilityLabel: "Khmer full stop"),
        QuickAccessItem("៕", accessibilityLabel: "Khmer final period"),
        QuickAccessItem("៖", accessibilityLabel: "Khmer sign camnuc pii kuuh"),
        QuickAccessItem("ៈ", accessibilityLabel: "Yukaleapintu"),
        QuickAccessItem("ៗ", accessibilityLabel: "Khmer repetition sign"),
        QuickAccessItem("៘", accessibilityLabel: "Khmer sign beyyal"),
        QuickAccessItem("៚", accessibilityLabel: "Khmer sign koomuut"),
        QuickAccessItem("៛", accessibilityLabel: "Khmer currency symbol riel"),
        QuickAccessItem("៊", accessibilityLabel: "Khmer sign triisap"),
        QuickAccessItem("័", accessibilityLabel: "Khmer sign samyok sannya"),
        QuickAccessItem("៌", accessibilityLabel: "Khmer sign robat"),
        QuickAccessItem("៍", accessibilityLabel: "Khmer sign toandakhiat"),
        QuickAccessItem("៏", accessibilityLabel: "Khmer sign ahsda"),
        QuickAccessItem("៎", accessibilityLabel: "Khmer sign kakabat"),
        QuickAccessItem("៑", accessibilityLabel: "Khmer sign viriam"),
        QuickAccessItem("៙", accessibilityLabel: "Khmer sign phnaek muan"),
    ]

    static let marks = [
        QuickAccessItem("។", accessibilityLabel: "Khmer full stop"),
        QuickAccessItem("៕", accessibilityLabel: "Khmer final period"),
        QuickAccessItem("៖", accessibilityLabel: "Khmer sign camnuc pii kuuh"),
        QuickAccessItem("ៈ", accessibilityLabel: "Yukaleapintu"),
        QuickAccessItem("ៗ", accessibilityLabel: "Khmer repetition sign"),
        QuickAccessItem("៘"),
        QuickAccessItem("៙"),
        QuickAccessItem("៚"),
        QuickAccessItem("៛", accessibilityLabel: "Khmer currency symbol riel"),
        // Apple's Khmer shaper supplies the placeholder circle for isolated
        // nonspacing marks. An explicit ◌ would render a second circle.
        QuickAccessItem("៊"), QuickAccessItem("័"), QuickAccessItem("៌"), QuickAccessItem("៍"),
        QuickAccessItem("៏"), QuickAccessItem("៎"), QuickAccessItem("៑"),
    ]
}

// KeyboardChrome
// ==============
// Decides which input chrome rows are worth their height. Roman composition always
// owns the strip while composing; the candidate row is reserved only when its
// current surface has visible content.

enum KeyboardChrome {
    enum Presentation: Equatable {
        case hidden
        case charPickQuickAccess
        case charPickCandidates
        case englishSuggestions
        case quickAccess
        case composition
        // Spell mode: the spelling strip and the tab row fill both rows.
        case spell

        var rowCount: Int {
            switch self {
            case .hidden:
                return 0
            case .charPickQuickAccess, .charPickCandidates, .englishSuggestions:
                return 1
            case .quickAccess, .composition, .spell:
                return 2
            }
        }

        var rows: Rows {
            switch self {
            case .hidden:
                return .none
            case .charPickQuickAccess, .charPickCandidates, .englishSuggestions:
                return .candidateOnly
            case .quickAccess, .composition, .spell:
                return .stripAndCandidate
            }
        }
    }

    static func presentation(
        isEnglish: Bool,
        keyboardState: KeyboardState,
        romanHint: String,
        state: IosRenderState
    ) -> Presentation {
        if keyboardState == .spell { return .spell }
        if isEnglish { return .englishSuggestions }
        if keyboardState == .charPick {
            return state.candidates.isEmpty ? .charPickQuickAccess : .charPickCandidates
        }
        let isComposing = !romanHint.isEmpty || !state.segments.isEmpty || !state.preedit.isEmpty
        return isComposing ? .composition : .quickAccess
    }

    enum Rows: Equatable {
        case none
        case stripOnly
        case candidateOnly
        case stripAndCandidate
    }

}
