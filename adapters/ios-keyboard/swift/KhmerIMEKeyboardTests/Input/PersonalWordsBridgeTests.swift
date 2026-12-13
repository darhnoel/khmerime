import XCTest
@testable import KhmerIMEKeyboard

// PersonalWordsBridgeTests
// ========================
// The UniFFI seam for personal words and the spelling editor: a saved word ranks first and is
// flagged; the editor fixes a word syllable by syllable; the spell target round-trips into a commit.

final class PersonalWordsBridgeTests: XCTestCase {

    func testPersonalWordFirst() {
        let session = KeyboardSession()
        _ = session.setPersonalWords([IosPersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
        var state = session.focusIn()
        for ch in "meyli" {
            state = session.sendCharacter(String(ch))
        }

        XCTAssertTrue(state.phraseCandidates[0].personal, "first phrase must be flagged personal")
        XCTAssertEqual(state.phraseCandidates[0].text, "ម៉ីលិ")
        XCTAssertEqual(state.candidates[0], "ម៉ីលិ")
        XCTAssertTrue(state.candidatePersonal[0], "candidatePersonal is parallel to candidates")
        XCTAssertEqual(state.candidates.count, state.candidatePersonal.count)
    }

    func testSpellTargetAndFinishSpellCommitTheSpelledWord() {
        let session = KeyboardSession()
        _ = session.focusIn()
        XCTAssertNil(session.spellTarget(), "nothing composing means no spell target")

        for ch in "meyli" {
            _ = session.sendCharacter(String(ch))
        }
        let target = try! XCTUnwrap(session.spellTarget())
        XCTAssertEqual(target.roman, "meyli")
        XCTAssertNil(target.segmentIndex)

        _ = session.setPersonalWords([IosPersonalWord(roman: "meyli", khmer: "ម៉ីលិ")])
        let state = session.finishSpell(target, khmer: "ម៉ីលិ")
        XCTAssertEqual(state.commitText, "ម៉ីលិ")
    }

    func testSpellEditorMeyliFix() {
        let editor = KhmerSpellEditor(initial: "ម៉ែលី")
        var snap = editor.selectSyllable(index: 0)
        XCTAssertEqual(snap.parts, ["ម", "៉", "ែ"])
        _ = editor.selectPart(index: 2)
        _ = editor.press(text: "ី")
        _ = editor.selectSyllable(index: 1)
        _ = editor.selectPart(index: 1)
        snap = editor.press(text: "ិ")
        XCTAssertEqual(snap.text, "ម៉ីលិ")
        XCTAssertTrue(snap.canSave)
    }

    func testSpellLayoutFirstConsonantRowHasTenKeys() {
        let rows: [[IosSpellKey]] = spellLayout(tab: 0)
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0].count, 10)
        XCTAssertEqual(rows[0][0].kind, "text")
        XCTAssertEqual(rows[3].last?.kind, "backspace")
        XCTAssertEqual(rows[3][3].kind, "coeng")
        XCTAssertNil(rows[3][3].text)
    }

    func testCoengArmingSwitchesTabAndClusters() {
        let editor = KhmerSpellEditor(initial: "")
        _ = editor.press(text: "ស")
        var snap = editor.toggleCoeng()
        XCTAssertEqual(snap.tab, 0)
        XCTAssertTrue(snap.coengArmed)
        _ = editor.press(text: "រ")
        snap = editor.press(text: "ី")
        XCTAssertEqual(snap.text, "ស្រី")
        XCTAssertEqual(snap.syllables.count, 1)
    }

    func testTabCursorBackspaceAndSelectionRoundTrip() {
        let editor = KhmerSpellEditor(initial: "ស្រី")
        XCTAssertEqual(editor.setTab(tab: 2).tab, 2)
        XCTAssertEqual(editor.setCursor(index: 99).cursor, 4)
        XCTAssertEqual(editor.selectSyllable(index: 0).selectedSyllable, 0)
        XCTAssertNil(editor.clearSelection().selectedSyllable)
        XCTAssertEqual(editor.backspace().text, "ស្រ")
        XCTAssertEqual(editor.snapshot().text, "ស្រ")
    }
}
