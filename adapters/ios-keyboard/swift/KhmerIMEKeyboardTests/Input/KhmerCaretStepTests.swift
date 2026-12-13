import XCTest
@testable import KhmerIMEKeyboard

final class KhmerCaretStepTests: XCTestCase {

    func test_subscriptStaysWithItsConsonant() {
        XCTAssertEqual(KhmerCaretStep.left("ខ្ញុំ"), 5)
        XCTAssertEqual(KhmerCaretStep.right("ខ្ញុំ"), 5)
    }

    func test_lastClusterOnly() {
        XCTAssertEqual(KhmerCaretStep.left("ទៅផ្សារ"), 1)
        XCTAssertEqual(KhmerCaretStep.left("ទៅផ្សា"), 4)
    }

    func test_doubleSubscriptIsOneStep() {
        XCTAssertEqual(KhmerCaretStep.right("ស្ត្រី"), 6)
    }

    func test_emojiIsOneStep() {
        XCTAssertEqual(KhmerCaretStep.left("a👍"), 2)
        XCTAssertEqual(KhmerCaretStep.right("👍a"), 2)
    }

    func test_edgesReturnZero() {
        XCTAssertEqual(KhmerCaretStep.left(""), 0)
        XCTAssertEqual(KhmerCaretStep.right(""), 0)
    }
}
