import XCTest
@testable import KhmerIMEKeyboard

final class KeyboardLayerVisibilityTests: XCTestCase {

    func test_qwertyShowsOnlyQwertyLayer() {
        let visibility = KeyboardLayerVisibility(state: .qwerty)

        XCTAssertTrue(visibility.showsQwerty)
        XCTAssertFalse(visibility.showsNumeric)
        XCTAssertFalse(visibility.showsSymbols)
        XCTAssertTrue(visibility.showsCandidateRow)
    }

    func test_numericShowsOnlyNumericLayer() {
        let visibility = KeyboardLayerVisibility(state: .numeric)

        XCTAssertFalse(visibility.showsQwerty)
        XCTAssertTrue(visibility.showsNumeric)
        XCTAssertFalse(visibility.showsSymbols)
        XCTAssertTrue(visibility.showsCandidateRow)
    }

    func test_symbolsShowsOnlySymbolsLayer() {
        let visibility = KeyboardLayerVisibility(state: .symbols)

        XCTAssertFalse(visibility.showsQwerty)
        XCTAssertFalse(visibility.showsNumeric)
        XCTAssertTrue(visibility.showsSymbols)
        XCTAssertTrue(visibility.showsCandidateRow)
    }

    func test_charPickShowsQwertyLayerAndCandidateRow() {
        let visibility = KeyboardLayerVisibility(state: .charPick)

        XCTAssertTrue(visibility.showsQwerty)
        XCTAssertFalse(visibility.showsNumeric)
        XCTAssertFalse(visibility.showsSymbols)
        XCTAssertTrue(visibility.showsCandidateRow)
    }

    // Spell mode: the spelling keys take the key layers' and the candidate row's place.
    func test_spellHidesEveryKeyLayerAndTheCandidateRow() {
        let visibility = KeyboardLayerVisibility(state: .spell)

        XCTAssertFalse(visibility.showsQwerty)
        XCTAssertFalse(visibility.showsNumeric)
        XCTAssertFalse(visibility.showsSymbols)
        XCTAssertFalse(visibility.showsCandidateRow)
        XCTAssertTrue(visibility.showsSpell)
    }

    // The emoji panel covers the key layers and the candidate row (its search bar sits there);
    // the strip keeps the tool pill.
    func test_emojiPanelHidesTheKeyLayersAndTheCandidateRow() {
        let visibility = KeyboardLayerVisibility(state: .qwerty, emoji: .panel)

        XCTAssertFalse(visibility.showsQwerty)
        XCTAssertFalse(visibility.showsNumeric)
        XCTAssertFalse(visibility.showsSymbols)
        XCTAssertFalse(visibility.showsCandidateRow)
        XCTAssertTrue(visibility.showsStrip)
        XCTAssertTrue(visibility.showsEmojiPanel)
        XCTAssertTrue(visibility.showsEmojiSearchBar)
        XCTAssertFalse(visibility.showsEmojiSearchField)
    }

    // Emoji search: the letter keys edit the query, the search field takes the strip's row and
    // the results the candidate row.
    func test_emojiSearchShowsTheLetterKeysUnderTheSearchField() {
        let visibility = KeyboardLayerVisibility(state: .qwerty, emoji: .search)

        XCTAssertTrue(visibility.showsQwerty)
        XCTAssertTrue(visibility.showsCandidateRow)
        XCTAssertFalse(visibility.showsStrip)
        XCTAssertFalse(visibility.showsEmojiPanel)
        XCTAssertFalse(visibility.showsEmojiSearchBar)
        XCTAssertTrue(visibility.showsEmojiSearchField)
    }

    func test_closedEmojiShowsNoEmojiViews() {
        let visibility = KeyboardLayerVisibility(state: .qwerty)

        XCTAssertTrue(visibility.showsStrip)
        XCTAssertFalse(visibility.showsEmojiPanel)
        XCTAssertFalse(visibility.showsEmojiSearchBar)
        XCTAssertFalse(visibility.showsEmojiSearchField)
    }
}
