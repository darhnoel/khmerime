import XCTest
@testable import KhmerIMEKeyboard

// SavedWordsFilterTests
// =====================
// The app's saved-words list: newest first, search over roman (any case) and Khmer (substring).
// Same cases as the Android SavedWordsFilterTest. SavedWordsFilter.swift lives in the app and is
// compiled into this target too.

final class SavedWordsFilterTests: XCTestCase {

    // File order: oldest first.
    private let words = [
        PersonalWord(roman: "sokna", khmer: "សុខណា"),
        PersonalWord(roman: "sreyneang", khmer: "ស្រីនាង"),
        PersonalWord(roman: "sorali", khmer: "សុរាលិ"),
        PersonalWord(roman: "meyli", khmer: "ម៉ីលិ"),
    ]

    func testNewestFirst() {
        XCTAssertEqual(
            SavedWordsFilter.visible(words, query: "").map(\.word.roman),
            ["meyli", "sorali", "sreyneang", "sokna"]
        )
    }

    func testMatchesRomanIgnoringCase() {
        let matches = SavedWordsFilter.visible(words, query: "MEY")

        XCTAssertEqual(matches.map(\.word), [PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
        XCTAssertEqual(matches.first?.romanRange, 0..<3)
        XCTAssertNil(matches.first?.khmerRange)
    }

    // Ranges count UTF-16 units, as NSAttributedString does: ម៉ីលិ is five, លិ starts at 3.
    func testMatchesKhmerSubstring() {
        let matches = SavedWordsFilter.visible(words, query: "លិ")

        XCTAssertEqual(matches.map(\.word.roman), ["meyli", "sorali"])
        XCTAssertEqual(matches.first?.khmerRange, 3..<5)
        XCTAssertNil(matches.first?.romanRange)
    }

    func testEmptyQueryReturnsAll() {
        let matches = SavedWordsFilter.visible(words, query: "")

        XCTAssertEqual(matches.count, 4)
        XCTAssertTrue(matches.allSatisfy { $0.romanRange == nil && $0.khmerRange == nil })
        XCTAssertEqual(SavedWordsFilter.visible(words, query: "  ").count, 4)
    }

    func testRomanMatchAnywhereInTheWord() {
        let matches = SavedWordsFilter.visible(words, query: "so")

        XCTAssertEqual(matches.map(\.word.roman), ["sorali", "sokna"])
        XCTAssertEqual(matches.first?.romanRange, 0..<2)
    }

    func testSearchShowsFromThirtyWords() {
        XCTAssertEqual(SavedWordsFilter.searchThreshold, 30)
        XCTAssertFalse(SavedWordsFilter.showsSearch(total: 29))
        XCTAssertTrue(SavedWordsFilter.showsSearch(total: 30))
    }

    func testCountIsTotalOrShownOfTotal() {
        XCTAssertEqual(SavedWordsFilter.countLabel(shown: 512, total: 512, query: ""), "512")
        XCTAssertEqual(SavedWordsFilter.countLabel(shown: 4, total: 512, query: "so"), "4 / 512")
        XCTAssertEqual(SavedWordsFilter.countLabel(shown: 0, total: 512, query: "zz"), "0 / 512")
    }

    func testDoneNeedsRomanAndKhmer() {
        XCTAssertTrue(SavedWordsFilter.canSave(roman: "meyli", khmer: "ម៉ីលិ"))
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "", khmer: "ម៉ីលិ"))
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "meyli", khmer: ""))
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "  ", khmer: "ម៉ីលិ"))
    }

    // A saved word never holds a space: every kind of space goes, the rest stays as typed.
    func testCleanKeepsWhatWasTypedButNoSpaceOfAnyKind() {
        XCTAssertEqual(SavedWordsFilter.clean("MeyLi"), "MeyLi")
        XCTAssertEqual(SavedWordsFilter.clean(" mey\tli\n"), "meyli")
        XCTAssertEqual(SavedWordsFilter.clean("mey li\r\n"), "meyli")
        // No-break space, zero-width space, ideographic space, line separator.
        XCTAssertEqual(SavedWordsFilter.clean("ម៉ី\u{00A0}លិ"), "ម៉ីលិ")
        XCTAssertEqual(SavedWordsFilter.clean("ម៉ី\u{200B}លិ"), "ម៉ីលិ")
        XCTAssertEqual(SavedWordsFilter.clean("ម៉ី\u{3000}លិ\u{2028}"), "ម៉ីលិ")
        XCTAssertEqual(SavedWordsFilter.clean("ម៉ី លិ"), "ម៉ីលិ")
        // Zero-width joiner and non-joiner shape Khmer; they stay.
        XCTAssertEqual(SavedWordsFilter.clean("ក\u{200C}ខ\u{200D}"), "ក\u{200C}ខ\u{200D}")
    }

    // The roman becomes a lookup key of its ASCII letters and digits (Rust normalize_pack_key);
    // a roman with none of them could never match, so Done stays off.
    func testDoneNeedsALatinLetterOrDigitInTheRoman() {
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "មីលី", khmer: "ម៉ីលិ"))
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "-·-", khmer: "ម៉ីលិ"))
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "é", khmer: "ម៉ីលិ"))
        XCTAssertTrue(SavedWordsFilter.canSave(roman: "mey-li", khmer: "ម៉ីលិ"))
        XCTAssertTrue(SavedWordsFilter.canSave(roman: "2", khmer: "២"))
    }

    func testDoneRefusesAFieldOfOnlySpaces() {
        XCTAssertFalse(SavedWordsFilter.canSave(roman: "meyli", khmer: "\u{200B} \u{00A0}"))
    }

    // The delete confirm box names the word: the Khmer, a middle dot, the roman.
    func testDeleteMessageShowsKhmerThenRoman() {
        XCTAssertEqual(SavedWordsFilter.deleteMessage(PersonalWord(roman: "meyli", khmer: "មីលី")), "មីលី · meyli")
        XCTAssertEqual(SavedWordsFilter.deleteMessage(PersonalWord(roman: "SreyNeang", khmer: "ស្រីនាង")), "ស្រីនាង · SreyNeang")
    }
}
