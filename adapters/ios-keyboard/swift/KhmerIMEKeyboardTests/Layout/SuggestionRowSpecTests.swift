import XCTest
@testable import KhmerIMEKeyboard

// SuggestionRowSpecTests
// ======================
// What the word row (row 2) of the idle Khmer keyboard shows: the next-word row's words (the
// starter words when no word is predicted), or nothing while the row is not loaded yet or
// next-word is turned off. Mirrors the Android SuggestionRowSpecTest.

final class SuggestionRowSpecTests: XCTestCase {

    private let words = ["ខ្ញុំ", "សួស្តី", "អរគុណ", "ទៅ", "មក", "បាន", "មាន", "ជា"].map { IosNextWordItem(text: $0, learned: false) }

    func test_content_withNoPrediction_isTheStarterRow() {
        let row = IosNextWordRow(kind: .start, items: words)
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .words(words))
    }

    func test_content_whenDisabled_isEmpty() {
        let row = IosNextWordRow(kind: .start, items: words)
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: false), .empty)
    }

    func test_content_whenNotLoaded_isEmpty() {
        XCTAssertEqual(SuggestionRowSpec.content(row: nil, nextWordEnabled: true), .empty)
    }

    func test_emptyWordsRow_isEmpty() {
        let row = IosNextWordRow(kind: .next, items: [])
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .empty)
    }

    func test_startRow_showsAllEightWords() {
        let row = IosNextWordRow(kind: .start, items: words)
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .words(words))
    }

    func test_maxItems_capsTheWords() {
        let row = IosNextWordRow(kind: .start, items: words)
        XCTAssertEqual(
            SuggestionRowSpec.content(row: row, nextWordEnabled: true, maxItems: 3),
            .words(Array(words.prefix(3)))
        )
    }

    func test_defaultCap_isEight() {
        let row = IosNextWordRow(kind: .next, items: words + words)
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .words(words))
    }

    func test_nextRow_keepsLearnedFlags() {
        let items = [IosNextWordItem(text: "ខ្ញុំ", learned: true), IosNextWordItem(text: "ទៅ", learned: false)]
        let row = IosNextWordRow(kind: .next, items: items)
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .words(items))
    }

    // MARK: - NextWordPreference

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "test.nextword.\(UUID().uuidString)")!
    }

    func test_nextWordPreference_defaultsOn() {
        XCTAssertTrue(NextWordPreference(defaults: makeDefaults()).isEnabled)
    }

    func test_nextWordPreference_persistsOff() {
        let defaults = makeDefaults()
        NextWordPreference(defaults: defaults).setEnabled(false)
        XCTAssertFalse(NextWordPreference(defaults: defaults).isEnabled)
    }
}
