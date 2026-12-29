import UIKit
import XCTest
@testable import KhmerIMEKeyboard

final class ForgetCardViewTests: XCTestCase {

    private func makeView() -> (ForgetCardView, UIView) {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        let row = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 44))
        host.addSubview(row)
        let view = ForgetCardView(frame: host.bounds)
        host.addSubview(view)
        return (view, row)
    }

    func test_card_readsForget_andSitsUnderTheWord() {
        let (view, _) = makeView()

        view.showCard(under: CGRect(x: 20, y: 0, width: 60, height: 44))

        XCTAssertEqual(view.cardText, ForgetCopy.forgetAction)
        XCTAssertEqual(view.cardFrame.minY, 44 + ForgetCardView.gap)
        XCTAssertEqual(view.cardFrame.midX, 50, accuracy: 0.5)
    }

    func test_card_goesAboveTheWord_whenThereIsNoRoomBelow() {
        let (view, _) = makeView()

        view.showCard(under: CGRect(x: 20, y: 260, width: 60, height: 40))

        XCTAssertEqual(view.cardFrame.maxY, 260 - ForgetCardView.gap)
    }

    func test_card_staysInsideTheKeyboard_atTheEdge() {
        let (view, _) = makeView()

        view.showCard(under: CGRect(x: 370, y: 0, width: 20, height: 44))

        XCTAssertLessThanOrEqual(view.cardFrame.maxX, 390)
        XCTAssertGreaterThanOrEqual(view.cardFrame.minX, 0)
    }

    // While the card shows it takes every touch: on the card it forgets, elsewhere it closes.
    func test_card_tapOnTheCardForgets_tapElsewhereDismisses() {
        let (view, _) = makeView()
        var forgets = 0
        var dismisses = 0
        view.onForget = { forgets += 1 }
        view.onDismiss = { dismisses += 1 }
        view.showCard(under: CGRect(x: 20, y: 0, width: 60, height: 44))

        XCTAssertTrue(view.point(inside: CGPoint(x: 300, y: 250), with: nil))
        view.handleTap(at: CGPoint(x: view.cardFrame.midX, y: view.cardFrame.midY))
        view.handleTap(at: CGPoint(x: 300, y: 250))

        XCTAssertEqual(forgets, 1)
        XCTAssertEqual(dismisses, 1)
    }

    // The notice covers the row; touches outside it reach the keys.
    func test_notice_coversTheRow_andLetsOtherTouchesThrough() {
        let (view, row) = makeView()

        view.showNotice(word: "ទៅ", over: row)
        view.layoutIfNeeded()

        XCTAssertEqual(view.noticeFrame, row.frame)
        XCTAssertEqual(view.noticeMessage, ForgetCopy.forgotten("ទៅ"))
        XCTAssertEqual(view.undoTitle, ForgetCopy.undo)
        XCTAssertTrue(view.point(inside: CGPoint(x: 10, y: 20), with: nil))
        XCTAssertFalse(view.point(inside: CGPoint(x: 10, y: 200), with: nil))
    }

    func test_message_hasNoUndo_andLetsKeysThrough() {
        let (view, row) = makeView()
        var undos = 0
        view.onUndo = { undos += 1 }
        view.showNotice(word: "ទៅ", over: row)
        view.showMessage(VoiceCopy.needsFullAccess, over: row)
        view.layoutIfNeeded()

        XCTAssertEqual(view.noticeFrame, row.frame)
        XCTAssertEqual(view.noticeMessage, VoiceCopy.needsFullAccess)
        XCTAssertEqual(view.undoFrame.width, 0)
        view.handleTap(at: CGPoint(x: 380, y: 20))
        XCTAssertEqual(undos, 0)
        XCTAssertFalse(view.point(inside: CGPoint(x: 100, y: 200), with: nil))
    }

    // The whole sentence is readable on the narrowest phone.
    func test_message_fitsAnIPhoneSE() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 300))
        let row = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 44))
        host.addSubview(row)
        let view = ForgetCardView(frame: host.bounds)
        host.addSubview(view)
        view.showMessage(VoiceCopy.needsFullAccess, over: row)
        view.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(view.messageScale, 0.75)
    }

    func test_notice_undoTapRunsUndo() {
        let (view, row) = makeView()
        var undos = 0
        view.onUndo = { undos += 1 }
        view.showNotice(word: "ទៅ", over: row)
        view.layoutIfNeeded()

        view.handleTap(at: CGPoint(x: view.undoFrame.midX, y: view.undoFrame.midY))

        XCTAssertEqual(undos, 1)
    }

    // A long word shortens; Undo keeps its full width inside the row.
    func test_notice_longWord_keepsUndoVisible() {
        let (view, row) = makeView()

        view.showNotice(word: String(repeating: "ប្រទេសកម្ពុជា", count: 6), over: row)
        view.layoutIfNeeded()

        XCTAssertGreaterThanOrEqual(view.undoFrame.minX, row.frame.minX)
        XCTAssertLessThanOrEqual(view.undoFrame.maxX, row.frame.maxX)
        XCTAssertGreaterThanOrEqual(view.undoFrame.width, view.undoFittingWidth)
    }

    func test_hide_letsEveryTouchThrough() {
        let (view, row) = makeView()
        view.showNotice(word: "ទៅ", over: row)

        view.hide()

        XCTAssertTrue(view.isHidden)
        XCTAssertFalse(view.point(inside: CGPoint(x: 10, y: 20), with: nil))
    }
}
