import XCTest
@testable import KhmerIMEKeyboard

// LearnedWordsBridgeTests
// =======================
// The UniFFI seam for the next-word row and the learned words: the file body goes in and out as
// TSV, rows carry their kind and learned flag, and a forgotten pair restores.

final class LearnedWordsBridgeTests: XCTestCase {

    func testLearnedWordsRoundTripAndShapeTheStartRow() {
        let session = KeyboardSession()
        XCTAssertEqual(session.nextWordRow().kind, .digits)

        session.setLearnedWords("p\t<s>\tខ្ញុំ\t2\n")
        let row = session.nextWordRow(forText: "")

        XCTAssertEqual(row.kind, .start)
        XCTAssertEqual(row.items.first, IosNextWordItem(text: "ខ្ញុំ", learned: true))
        XCTAssertEqual(session.learnedWordsTsv(), "p\t<s>\tខ្ញុំ\t2\n")
        XCTAssertFalse(session.takeLearnedChanged(), "loading the file is not a change to save")
    }

    func testForgetThenRestoreAPair() throws {
        let session = KeyboardSession()
        session.setLearnedWords("p\t<s>\tខ្ញុំ\t3\n")
        _ = session.nextWordRow(forText: "")

        let pair = try XCTUnwrap(session.forgetLearned("ខ្ញុំ"))
        XCTAssertEqual(pair, IosForgottenPair(previous: "<s>", word: "ខ្ញុំ", count: 3))
        XCTAssertEqual(session.learnedWordsTsv(), "")
        XCTAssertTrue(session.takeLearnedChanged())

        session.restoreLearned(pair)
        XCTAssertEqual(session.learnedWordsTsv(), "p\t<s>\tខ្ញុំ\t3\n")
        session.clearLearned()
        XCTAssertEqual(session.learnedWordsTsv(), "")
    }

    func testLearningSettingSurvivesAModelModeSwitch() {
        let session = KeyboardSession()
        session.setLearnedWords("h\tខ្ញុំ\t2\n")
        session.setLearningEnabled(false)

        session.setModelMode(true)
        session.setModelMode(false)

        XCTAssertFalse(session.learningEnabled())
        XCTAssertEqual(session.learnedWordsTsv(), "h\tខ្ញុំ\t2\n")
    }
}
