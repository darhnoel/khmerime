import XCTest
import UIKit
@testable import KhmerIMEKeyboard

// A next-word chip and an idle tool segment give the same press feedback: both dim to the same
// alpha when touched and return to full alpha afterwards.
final class ChipPressFeedbackTests: XCTestCase {

    override func setUp() {
        super.setUp()
        UIView.setAnimationsEnabled(false)
    }

    override func tearDown() {
        UIView.setAnimationsEnabled(true)
        super.tearDown()
    }

    private func firstWordChip() -> UIView {
        let row = CandidateRowView(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        row.showIdleWords([IosNextWordItem(text: "ទៅ", learned: false)], onTap: { _ in }, onLongPress: { _, _ in })
        return row.idleWordChips[0]
    }

    private func toolButton() -> UIView {
        let strip = StripView(frame: CGRect(x: 0, y: 0, width: 390, height: 56))
        strip.showIdleTools(appearance: .system, active: nil) { _ in }
        return strip.idleToolButtons[0]
    }

    func test_chipAndToolButton_dimToTheSameAlphaOnPress_andRestoreIt() {
        for view in [firstWordChip(), toolButton()] {
            XCTAssertEqual(view.alpha, 1)

            view.touchesBegan(Set(), with: nil)
            XCTAssertEqual(view.alpha, ChipPressFeedback.pressedAlpha, accuracy: 0.001)
            view.touchesEnded(Set(), with: nil)
            XCTAssertEqual(view.alpha, 1, accuracy: 0.001)

            view.touchesBegan(Set(), with: nil)
            XCTAssertEqual(view.alpha, ChipPressFeedback.pressedAlpha, accuracy: 0.001)
            view.touchesCancelled(Set(), with: nil)
            XCTAssertEqual(view.alpha, 1, accuracy: 0.001, "a cancelled touch also restores")
        }
    }

    // UIKit's own highlight darkens a button's image. On a tool it would stack on the shared dim,
    // so a pressed tool icon would dim twice where a word chip dims once.
    func test_toolButton_leavesTheUIKitImageHighlightOff() {
        let button = toolButton() as? IdleToolButton
        XCTAssertNotNil(button)
        XCTAssertFalse(button?.adjustsImageWhenHighlighted ?? true)
    }

    func test_pressedAlpha_isTheChipDim() {
        XCTAssertEqual(ChipPressFeedback.pressedAlpha, 0.65)
    }
}
