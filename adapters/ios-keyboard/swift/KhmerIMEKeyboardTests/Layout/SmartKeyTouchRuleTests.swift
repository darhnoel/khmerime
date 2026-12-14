import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// While a word is typed (Khmer mode) the ✦ key rests: its top half types A and its bottom half
// (and the gap between ✦ and Z) types Z. Every other state keeps ✦ firing across its whole area.
final class SmartKeyTouchRuleTests: XCTestCase {

    private let frame = CGRect(x: 10, y: 100, width: 160, height: 120)

    private func target(composing: Bool, state: KeyboardState = .qwerty, x: CGFloat = 50, y: CGFloat) -> SmartKeyTarget {
        SmartKeyTouchRule.target(composing: composing, keyboardState: state, point: CGPoint(x: x, y: y), in: frame)
    }

    func test_whileComposing_topHalfOfSmartKey_typesA() {
        XCTAssertEqual(target(composing: true, y: 100), .letter("a"))
        XCTAssertEqual(target(composing: true, y: 159), .letter("a"))
    }

    func test_whileComposing_bottomHalfOfSmartKey_typesZ() {
        XCTAssertEqual(target(composing: true, y: 160), .letter("z"))
        XCTAssertEqual(target(composing: true, y: 219), .letter("z"))
    }

    func test_whileComposing_theGapBesideSmartKey_typesZ() {
        XCTAssertEqual(target(composing: true, x: 173, y: 110), .letter("z"))
    }

    func test_whileComposing_smartKeyNeverFires() {
        for y in stride(from: CGFloat(100), to: 220, by: 1) {
            for x in [CGFloat(10), 50, 100, 169, 173] {
                XCTAssertNotEqual(target(composing: true, x: x, y: y), .smartKey)
            }
        }
    }

    func test_idle_smartKeyFiresAcrossItsWholeArea() {
        for y in [CGFloat(100), 130, 160, 219] {
            XCTAssertEqual(target(composing: false, y: y), .smartKey)
        }
    }

    func test_charPick_smartKeyStaysActive() {
        for composing in [false, true] {
            for y in [CGFloat(100), 130, 160, 219] {
                XCTAssertEqual(target(composing: composing, state: .charPick, y: y), .smartKey)
            }
        }
    }

    // The dimmed look follows the chrome: on while a Composition is active, off once it ends.
    func test_restingLook_followsTheComposition() {
        XCTAssertTrue(SmartKeyTouchRule.rests(.composition))
        let idle: [KeyboardChrome.Presentation] = [.quickAccess, .charPickQuickAccess, .charPickCandidates, .englishSuggestions, .hidden, .spell]
        for presentation in idle {
            XCTAssertFalse(SmartKeyTouchRule.rests(presentation))
        }
    }
}
