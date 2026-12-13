import XCTest
@testable import KhmerIMEKeyboard

// SpellKeyRowSpecTests
// ====================
// Spelling keyboard key widths and keycap rules: each key takes `width` columns of a
// 10-column row (8 on the vowel tab). Mirrors the Android SpellKeyRowSpecTest.

final class SpellKeyRowSpecTests: XCTestCase {

    func testConsonantLastRow() {
        let lastRow = SpellKeyRowSpec.layout(tab: 0)[3]
        XCTAssertEqual(SpellKeyRowSpec.columnWidths(lastRow, totalWidth: 390), [39, 39, 39, 156, 117])
    }

    func testVowelRowsAreEightAcross() {
        let firstRow = SpellKeyRowSpec.layout(tab: 1)[0]
        XCTAssertEqual(SpellKeyRowSpec.columnWidths(firstRow, totalWidth: 400), Array(repeating: 50, count: 8))
    }

    func testWidthsAlwaysFillTheRow() {
        let row = SpellKeyRowSpec.layout(tab: 2)[3]
        XCTAssertEqual(SpellKeyRowSpec.columnWidths(row, totalWidth: 393).reduce(0, +), 393, accuracy: 0.001)
    }

    // Apple's Khmer shaper draws its own dotted circle under a lone vowel sign, so marks stay
    // as they are (a lone ្ too); a subscript consonant gets an explicit ◌ like the candidate row.
    func testSubscriptsSitOnADottedCircle() {
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("ក", coengArmed: false), "ក")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("ា", coengArmed: false), "ា")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("្រ", coengArmed: false), "◌្រ")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("្", coengArmed: false), "្", "a lone ្ gets the shaper's circle")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("ឥ", coengArmed: false), "ឥ")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("១", coengArmed: false), "១")
    }

    func testArmedConsonantsShowTheirSubscriptAndLoIsInert() {
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("ក", coengArmed: true), "◌្ក")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("ា", coengArmed: true), "ា")
        XCTAssertEqual(SpellKeyRowSpec.keyLabel("ឡ", coengArmed: true), "ឡ", "ឡ has no subscript form, so it stays plain")
        XCTAssertTrue(SpellKeyRowSpec.isInert("ឡ", coengArmed: true))
        XCTAssertFalse(SpellKeyRowSpec.isInert("ឡ", coengArmed: false))
        XCTAssertFalse(SpellKeyRowSpec.isInert("រ", coengArmed: true))
    }

    func testASelectedPartOpensTheTabItsReplacementIsOn() {
        XCTAssertEqual(SpellKeyRowSpec.tabForPart("ម"), 0)
        XCTAssertEqual(SpellKeyRowSpec.tabForPart("្រ"), 0)
        XCTAssertEqual(SpellKeyRowSpec.tabForPart("ែ"), 1)
        XCTAssertEqual(SpellKeyRowSpec.tabForPart("៉"), 1)
        XCTAssertEqual(SpellKeyRowSpec.tabForPart("ឥ"), 2)
        XCTAssertEqual(SpellKeyRowSpec.tabForPart("៎"), 2)
        XCTAssertNil(SpellKeyRowSpec.tabForPart("x"))
    }

    // Selecting a subscript part arms the subscript and opens the consonants; a vowel part
    // disarms it and opens the vowels. Shared by the keyboard and the app's spelling panel.
    func testSelectPartOpensThePartsTab() {
        let editor = KhmerSpellEditor(initial: "ខ្មែរ")
        _ = editor.selectSyllable(index: 0)
        var snapshot = editor.snapshot()
        let subscriptIndex = snapshot.parts.firstIndex { $0.unicodeScalars.first == "\u{17D2}" }
        let vowelIndex = snapshot.parts.firstIndex { $0 == "ែ" }
        XCTAssertNotNil(subscriptIndex)
        XCTAssertNotNil(vowelIndex)

        snapshot = SpellKeyRowSpec.selectPart(editor, index: subscriptIndex!)
        XCTAssertTrue(snapshot.coengArmed)
        XCTAssertEqual(snapshot.tab, 0)

        snapshot = SpellKeyRowSpec.selectPart(editor, index: vowelIndex!)
        XCTAssertFalse(snapshot.coengArmed)
        XCTAssertEqual(snapshot.tab, 1)
    }
}
