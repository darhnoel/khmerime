import XCTest
@testable import KhmerIMEKeyboard

// The app reports its text late: each test says what the app has caught up with.
final class MarkedTextVoiceFieldTests: XCTestCase {
    private var reported: String?
    private var calls: [String] = []
    private lazy var field = MarkedTextVoiceField(
        context: { [unowned self] in reported },
        mark: { [unowned self] in calls.append("mark \($0)") },
        insert: { [unowned self] in calls.append("insert \($0)") },
        unmark: { [unowned self] in calls.append("unmark") }
    )

    // Inserted over the underlined words, so the caret ends up after them.
    func test_commit_insertsOverTheUnderlinedWords() {
        field.compose("ទៅ")
        field.commit("ទៅផ្ទះ")
        XCTAssertEqual(calls, ["mark ទៅ", "insert ទៅផ្ទះ"])
    }

    func test_commitOfNothing_removesTheUnderlinedWords() {
        field.compose("ទៅ")
        field.commit("")
        XCTAssertEqual(calls, ["mark ទៅ", "mark ", "unmark"])
    }

    func test_anAppThatIsBehind_stillHasTheWords() {
        reported = "សួស្តី"
        field.compose("ទៅ")
        XCTAssertTrue(field.hasWords, "nothing has arrived yet")
        field.compose("ទៅផ្ទះ")
        reported = "សួស្តីទៅ"
        XCTAssertTrue(field.hasWords, "the first words have arrived")
        reported = "សួស្តីទៅផ្ទះ"
        XCTAssertTrue(field.hasWords)
    }

    func test_aSentMessage_hasNoWords() {
        reported = nil
        field.compose("ទៅ")
        reported = "ទៅ"
        XCTAssertTrue(field.hasWords)
        reported = nil
        XCTAssertFalse(field.hasWords, "the words arrived, then the field was emptied")
    }

    func test_aMovedCaret_hasNoWords() {
        reported = "សួស្តី"
        field.compose("ទៅ")
        reported = "សួ"
        XCTAssertFalse(field.hasWords)
    }

    // The app reports only the end of a long text.
    func test_aShortenedReport_stillHasTheWords() {
        field.compose("hello how are you")
        reported = "how are you"
        XCTAssertTrue(field.hasWords)
    }

    func test_theNextWords_startAfresh() {
        reported = ""
        field.compose("ទៅ")
        field.commit("ទៅ")
        reported = "ទៅ។"
        XCTAssertEqual(field.characterBeforeCaret, "។")
        field.compose("ខ្ញុំ")
        XCTAssertTrue(field.hasWords)
    }
}
