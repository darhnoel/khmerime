import XCTest
@testable import KhmerIMEKeyboard

final class RomanFieldDiffTests: XCTestCase {

    func test_backspaceMidRoman_rewritesOnlyTheTail() {
        let edit = RomanFieldDiff.edit(from: "knhomtouphsar", to: "knhomtophsar")
        XCTAssertEqual(edit.deleteCount, 6)
        XCTAssertEqual(edit.insert, "phsar")
    }

    func test_letterMidRoman_rewritesOnlyTheTail() {
        let edit = RomanFieldDiff.edit(from: "knhomtophsar", to: "knhomtovphsar")
        XCTAssertEqual(edit.deleteCount, 5)
        XCTAssertEqual(edit.insert, "vphsar")
    }

    func test_appendAtTheEnd_deletesNothing() {
        let edit = RomanFieldDiff.edit(from: "knhom", to: "knhoma")
        XCTAssertEqual(edit.deleteCount, 0)
        XCTAssertEqual(edit.insert, "a")
    }

    func test_sameText_isNoEdit() {
        let edit = RomanFieldDiff.edit(from: "ab", to: "ab")
        XCTAssertEqual(edit.deleteCount, 0)
        XCTAssertEqual(edit.insert, "")
    }
}
