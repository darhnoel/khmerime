import Foundation

struct QuickAccessItem: Equatable {
    let displayText: String
    let commitText: String
    let accessibilityLabel: String?
    // The chip's point size; nil = the row's usual size (emoji results show larger).
    let fontSize: CGFloat?

    init(_ displayText: String, commitText: String? = nil, accessibilityLabel: String? = nil, fontSize: CGFloat? = nil) {
        self.displayText = displayText
        self.commitText = commitText ?? displayText
        self.accessibilityLabel = accessibilityLabel
        self.fontSize = fontSize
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
        // English between words: the tool pill (with the globe) fills the one English row.
        case englishIdle
        case quickAccess
        case composition
        // Spell mode: the spelling strip and the tab row fill both rows.
        case spell
        // The emoji panel: the tool pill and the search bar.
        case emojiPanel
        // Emoji search: the search field and the results. `composing`: a word of the query is
        // being typed, so ✦, 123, EN and ☺ rest as in a composition.
        case emojiSearch(composing: Bool)

        var rowCount: Int {
            switch self {
            case .hidden:
                return 0
            case .charPickQuickAccess, .charPickCandidates, .englishSuggestions, .englishIdle:
                return 1
            case .quickAccess, .composition, .spell, .emojiPanel, .emojiSearch:
                return 2
            }
        }

        var rows: Rows {
            switch self {
            case .hidden:
                return .none
            case .charPickQuickAccess, .charPickCandidates, .englishSuggestions, .englishIdle:
                return .candidateOnly
            case .quickAccess, .composition, .spell, .emojiPanel, .emojiSearch:
                return .stripAndCandidate
            }
        }
    }

    static func presentation(
        isEnglish: Bool,
        typingEnglishWord: Bool = false,
        keyboardState: KeyboardState,
        romanHint: String,
        state: IosRenderState,
        emoji: EmojiMode = .closed
    ) -> Presentation {
        if keyboardState == .spell { return .spell }
        let isComposing = !romanHint.isEmpty || !state.segments.isEmpty || !state.preedit.isEmpty
        switch emoji {
        case .panel: return .emojiPanel
        case .search: return .emojiSearch(composing: isComposing && !isEnglish && keyboardState != .charPick)
        case .closed: break
        }
        if isEnglish { return typingEnglishWord ? .englishSuggestions : .englishIdle }
        if keyboardState == .charPick {
            return state.candidates.isEmpty ? .charPickQuickAccess : .charPickCandidates
        }
        return isComposing ? .composition : .quickAccess
    }

    enum Rows: Equatable {
        case none
        case stripOnly
        case candidateOnly
        case stripAndCandidate
    }

}

extension SmartKeyTouchRule {
    /// True when the ✦ key shows its resting (dimmed) look: a Composition is active (in the app
    /// or in the emoji search).
    static func rests(_ presentation: KeyboardChrome.Presentation) -> Bool {
        presentation == .composition || presentation == .emojiSearch(composing: true)
    }
}
