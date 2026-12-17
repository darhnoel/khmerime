import XCTest
@testable import KhmerIMEKeyboard

// KeyboardChromeTests
// ===================
// The chrome rows are shown only when a mode has content for them.

final class KeyboardChromeTests: XCTestCase {

    func test_quickAccessSpec_ownsExactDigits() {
        XCTAssertEqual(QuickAccessSpec.digits.map(\.commitText).joined(), "១២៣៤៥៦៧៨៩០")
    }

    // The 16 marks ride on the A..L, Z..N and M keys as long-press hints, in key order. A hint
    // is the bare mark: Apple's Khmer shaper adds the dotted circle to an isolated combining mark.
    func test_keyMarks_areInKeyOrder_bare() {
        XCTAssertEqual(
            QuickAccessSpec.keyMarks.map(\.commitText),
            ["។", "៕", "៖", "ៈ", "ៗ", "៘", "៚", "៛", "៊", "័", "៌", "៍", "៏", "៎", "៑", "៙"]
        )
        XCTAssertEqual(QuickAccessSpec.keyMarks.map(\.displayText), QuickAccessSpec.keyMarks.map(\.commitText))
        XCTAssertTrue(QuickAccessSpec.keyMarks.allSatisfy { !($0.accessibilityLabel ?? "").isEmpty })
    }

    // The labels are the Unicode character names, the same as Android's.
    func test_keyMarks_carryTheUnicodeNames() {
        XCTAssertEqual(
            QuickAccessSpec.keyMarks.map { $0.accessibilityLabel ?? "" },
            [
                "Khmer full stop", "Khmer final period", "Khmer sign camnuc pii kuuh", "Yukaleapintu",
                "Khmer repetition sign", "Khmer sign beyyal", "Khmer sign koomuut", "Khmer currency symbol riel",
                "Khmer sign triisap", "Khmer sign samyok sannya", "Khmer sign robat", "Khmer sign toandakhiat",
                "Khmer sign ahsda", "Khmer sign kakabat", "Khmer sign viriam", "Khmer sign phnaek muan",
            ]
        )
    }

    func test_presentation_followsMobileTwoOneZeroRowContract() {
        let empty = makeState(candidates: [])
        let charPickResults = makeState(candidates: ["ក", "ខ"])

        let presentations = [
            KeyboardChrome.presentation(isEnglish: false, keyboardState: .qwerty, romanHint: "", state: empty),
            KeyboardChrome.presentation(isEnglish: false, keyboardState: .numeric, romanHint: "", state: empty),
            KeyboardChrome.presentation(isEnglish: false, keyboardState: .symbols, romanHint: "", state: empty),
            KeyboardChrome.presentation(isEnglish: false, keyboardState: .qwerty, romanHint: "nhom", state: empty),
            KeyboardChrome.presentation(isEnglish: false, keyboardState: .charPick, romanHint: "", state: empty),
            KeyboardChrome.presentation(isEnglish: false, keyboardState: .charPick, romanHint: "", state: charPickResults),
            KeyboardChrome.presentation(isEnglish: true, keyboardState: .qwerty, romanHint: "", state: empty),
            KeyboardChrome.presentation(isEnglish: true, typingEnglishWord: true, keyboardState: .qwerty,
                                        romanHint: "", state: empty),
        ]

        XCTAssertEqual(
            presentations,
            [.quickAccess, .quickAccess, .quickAccess, .composition,
             .charPickQuickAccess, .charPickCandidates, .englishIdle, .englishSuggestions]
        )
        // English keeps one row: the tool pill (with the globe) between words, the word
        // suggestions while a word is typed, so the keyboard height does not jump.
        XCTAssertEqual(presentations.map(\.rowCount), [2, 2, 2, 2, 1, 1, 1, 1])
        XCTAssertEqual(
            presentations.map(\.rows),
            [.stripAndCandidate, .stripAndCandidate, .stripAndCandidate, .stripAndCandidate,
             .candidateOnly, .candidateOnly, .candidateOnly, .candidateOnly]
        )
        XCTAssertEqual(
            KeyboardChrome.presentation(
                isEnglish: false, keyboardState: .numeric, romanHint: "nhom", state: empty
            ),
            .composition,
            "switching to 123 while composing must preserve composition chrome"
        )
    }

    // MARK: - helpers

    // Spell mode keeps both chrome rows, so the keyboard keeps its height while spelling.
    func test_spellModeKeepsBothRows() {
        let presentation = KeyboardChrome.presentation(
            isEnglish: false, keyboardState: .spell, romanHint: "meyli", state: makeState(candidates: [])
        )
        XCTAssertEqual(presentation, .spell)
        XCTAssertEqual(presentation.rows, .stripAndCandidate)
    }

    // The emoji panel keeps both rows: the tool pill and the search bar. Search keeps them too:
    // the search field and the results. A word typed into the search rests ✦, 123, EN and ☺.
    func test_emojiModesKeepBothRows() {
        let empty = makeState(candidates: [])
        let panel = KeyboardChrome.presentation(
            isEnglish: false, keyboardState: .qwerty, romanHint: "", state: empty, emoji: .panel
        )
        XCTAssertEqual(panel, .emojiPanel)
        XCTAssertEqual(panel.rows, .stripAndCandidate)

        let idleSearch = KeyboardChrome.presentation(
            isEnglish: false, keyboardState: .qwerty, romanHint: "", state: empty, emoji: .search
        )
        XCTAssertEqual(idleSearch, .emojiSearch(composing: false))
        XCTAssertEqual(idleSearch.rows, .stripAndCandidate)
        XCTAssertFalse(SmartKeyTouchRule.rests(idleSearch))

        let typing = KeyboardChrome.presentation(
            isEnglish: false, keyboardState: .qwerty, romanHint: "srolanh", state: empty, emoji: .search
        )
        XCTAssertEqual(typing, .emojiSearch(composing: true))
        XCTAssertTrue(SmartKeyTouchRule.rests(typing))

        XCTAssertEqual(
            KeyboardChrome.presentation(isEnglish: true, keyboardState: .qwerty, romanHint: "", state: empty, emoji: .panel),
            .emojiPanel,
            "English mode opens the same panel"
        )
    }

    private func makeState(
        candidates: [String],
        phraseCandidates: [String] = [],
        selectedPhraseIndex: UInt64 = 0,
        segmentEditActive: Bool = false
    ) -> IosRenderState {
        IosRenderState(
            candidates: candidates,
            selectedIndex: nil,
            preedit: "",
            segments: [],
            focusedSegmentIndex: nil,
            commitText: nil,
            segmentEditActive: segmentEditActive,
            segmentEditIndex: nil,
            phraseCandidates: phraseCandidates.map {
                IosPhraseCandidate(text: $0, segments: [], fromModel: false, lexiconVerified: true)
            },
            selectedPhraseIndex: selectedPhraseIndex
        )
    }
}
