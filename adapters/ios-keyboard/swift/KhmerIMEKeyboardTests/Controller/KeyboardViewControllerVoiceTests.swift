import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// Voice typing in the running keyboard: the recorder takes the tool pill's place and the keys stay.
final class KeyboardViewControllerVoiceTests: XCTestCase {

    private var recognizer: FakeVoiceRecognizer!
    private var allowed = true

    override func setUp() {
        super.setUp()
        recognizer = FakeVoiceRecognizer()
        allowed = true
        VoiceSupport.installed = VoiceSupport(
            isAllowed: { [unowned self] _ in allowed },
            makeRecognizer: { [unowned self] _ in recognizer }
        )
    }

    override func tearDown() {
        VoiceSupport.installed = nil
        super.tearDown()
    }

    private func makeController() -> KeyboardViewController {
        let controller = KeyboardViewController()
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        controller.viewDidAppear(false)
        return controller
    }

    private func isShown(_ view: UIView?) -> Bool {
        var current = view
        while let v = current {
            if v.isHidden { return false }
            current = v.superview
        }
        return view != nil
    }

    private func recorder(_ c: KeyboardViewController) -> VoiceRecorderView? {
        c.view.allDescendants(ofType: VoiceRecorderView.self).first
    }

    private func pillShown(_ c: KeyboardViewController) -> Bool {
        c.view.allDescendants(ofType: IdleToolPillView.self).contains { isShown($0) }
    }

    func test_withoutAnEngine_thePillHasNoMicrophone() {
        VoiceSupport.installed = nil
        let pill = makeController().view.allDescendants(ofType: IdleToolPillView.self).first
        XCTAssertEqual(pill?.buttons.map(\.tool), [.globe, .appearance, .settings, .savedWords])
    }

    func test_withAnEngine_theMicrophoneIsTheLastTool() {
        let pill = makeController().view.allDescendants(ofType: IdleToolPillView.self).first
        XCTAssertEqual(pill?.buttons.last?.tool, .voice)
    }

    // Real touch points: nothing lies over the tools or the recorder's buttons.
    func test_aTouchReachesEveryToolAndTheRecordersButtons() {
        let c = makeController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667)) // iPhone SE
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.addSubview(c.view)
        c.view.frame = CGRect(x: 0, y: 667 - (c.keyboardHeightConstant ?? 0), width: 375, height: c.keyboardHeightConstant ?? 0)
        c.view.layoutIfNeeded()
        func touched(_ v: UIView) -> UIView? { window.hitTest(v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), to: window), with: nil) }

        let pill = c.view.allDescendants(ofType: IdleToolPillView.self).first { isShown($0) }
        XCTAssertEqual(pill?.buttons.count, 5)
        for button in pill?.buttons ?? [] { XCTAssertTrue(touched(button) === button, "\(button.tool)") }

        c.idleToolTapped(.voice)
        c.view.layoutIfNeeded()
        for button in [recorder(c)!.cancelButton, recorder(c)!.stopButton] { XCTAssertTrue(touched(button) === button) }
    }

    func test_theRecorderTakesThePillsPlace_andGivesItBack() {
        let c = makeController()
        let height = c.keyboardHeightConstant
        XCTAssertFalse(isShown(recorder(c)))
        c.idleToolTapped(.voice)
        XCTAssertEqual(recognizer.calls, ["start"])
        XCTAssertTrue(isShown(recorder(c)))
        XCTAssertFalse(pillShown(c))
        XCTAssertEqual(c.keyboardHeightConstant, height)
        recorder(c)?.stopButton.sendActions(for: .touchUpInside)
        XCTAssertFalse(isShown(recorder(c)))
        XCTAssertTrue(pillShown(c))
        XCTAssertEqual(recognizer.calls, ["start", "stop"])
    }

    func test_discard_endsTheRecording() {
        let c = makeController()
        c.idleToolTapped(.voice)
        recognizer.onPartial("ទៅ")
        recorder(c)?.cancelButton.sendActions(for: .touchUpInside)
        XCTAssertFalse(isShown(recorder(c)))
        XCTAssertEqual(recognizer.calls, ["start", "stop"], "the words are dropped, so nothing is settled")
    }

    func test_english_showsTheRecorderInItsOneRow() {
        let c = makeController()
        c.toggleEnglishTapped()
        defer { c.toggleEnglishTapped() }
        c.idleToolTapped(.voice)
        XCTAssertTrue(isShown(recorder(c)))
        XCTAssertFalse(pillShown(c))
    }

    func test_emoji_waitsForTheLastWordsThenOpens() {
        let c = makeController()
        c.idleToolTapped(.voice)
        recognizer.onPartial("ទៅ")
        c.emojiTapped()
        XCTAssertEqual(c.emojiMode, .closed)
        recognizer.onSettled("ទៅ")
        XCTAssertEqual(c.emojiMode, .panel)
        XCTAssertFalse(isShown(recorder(c)))
    }

    func test_hidingTheKeyboard_turnsTheMicrophoneOff() {
        let c = makeController()
        c.idleToolTapped(.voice)
        c.viewWillDisappear(false)
        XCTAssertEqual(recognizer.calls, ["start", "stop"])
        c.viewDidDisappear(false)
    }

    func test_withoutPermission_nothingIsRecorded() {
        allowed = false
        let c = makeController()
        c.idleToolTapped(.voice)
        XCTAssertEqual(recognizer.calls, [])
        XCTAssertFalse(isShown(recorder(c)))
    }

    func test_theTimeReadsLikeAClock() {
        XCTAssertEqual(VoiceRecorderView.timeText(4), "0:04")
        XCTAssertEqual(VoiceRecorderView.timeText(75), "1:15")
    }
}
