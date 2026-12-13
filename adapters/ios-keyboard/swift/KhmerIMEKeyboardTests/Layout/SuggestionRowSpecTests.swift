import XCTest
@testable import KhmerIMEKeyboard

// SuggestionRowSpecTests
// ======================
// What the first row of the idle Khmer keyboard shows: the next-word row's words, or the
// digits. Mirrors the Android SuggestionRowSpecTest.

final class SuggestionRowSpecTests: XCTestCase {

    private let words = ["ខ្ញុំ", "សួស្តី", "អរគុណ", "ទៅ", "មក", "បាន", "មាន", "ជា"].map { IosNextWordItem(text: $0, learned: false) }

    func test_digitsKind_showsDigits() {
        let row = IosNextWordRow(kind: .digits, items: [])
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .digits)
    }

    func test_nilRow_showsDigits() {
        XCTAssertEqual(SuggestionRowSpec.content(row: nil, nextWordEnabled: true), .digits)
    }

    func test_emptyWordsRow_showsDigits() {
        let row = IosNextWordRow(kind: .next, items: [])
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: true), .digits)
    }

    func test_disabled_showsDigits() {
        let row = IosNextWordRow(kind: .start, items: words)
        XCTAssertEqual(SuggestionRowSpec.content(row: row, nextWordEnabled: false), .digits)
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
