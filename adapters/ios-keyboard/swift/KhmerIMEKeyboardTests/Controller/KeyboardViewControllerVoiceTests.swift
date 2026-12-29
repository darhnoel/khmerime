import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// Voice typing in the running keyboard: the recorder takes the tool pill's place and the keys stay.
// Answers for Full Access, which only iOS can turn on, and notes what the keyboard opens.
private final class TestKeyboard: KeyboardViewController {
    var fullAccess = true
    private(set) var opened: [AppLink] = []
    override var hasFullAccess: Bool { fullAccess }
    override func openApp(_ link: AppLink) { opened.append(link) }
}

final class KeyboardViewControllerVoiceTests: XCTestCase {

    private var recognizer: FakeVoiceRecognizer!
    private var allowed = true

    override func setUp() {
        super.setUp()
        recognizer = FakeVoiceRecognizer()
        allowed = true
        VoiceSupport.installed = VoiceSupport(
            microphoneAllowed: { [unowned self] in allowed },
            makeRecognizer: { [unowned self] _ in recognizer }
        )
    }

    override func tearDown() {
        VoiceSupport.installed = nil
        super.tearDown()
    }

    private func makeController() -> TestKeyboard {
        let controller = TestKeyboard()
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

    // The app asks for the microphone; nothing asks before the tap.
    func test_microphoneNotAllowedYet_opensTheAppToAsk() {
        allowed = false
        let c = makeController()
        XCTAssertEqual(c.opened, [])
        c.idleToolTapped(.voice)
        XCTAssertEqual(c.opened, [.microphone])
        XCTAssertEqual(recognizer.calls, [])
        XCTAssertFalse(isShown(recorder(c)))
    }

    // Allowed once, then turned off in the phone's Settings.
    func test_microphoneRefusedAtTheStart_opensTheApp() {
        let c = makeController()
        c.idleToolTapped(.voice)
        recognizer.onFailed(.microphoneNotAllowed)
        XCTAssertEqual(c.opened, [.microphone])
        XCTAssertFalse(isShown(recorder(c)))
        XCTAssertTrue(pillShown(c))
    }

    func test_anotherFailure_opensNothing() {
        let c = makeController()
        c.idleToolTapped(.voice)
        recognizer.onFailed(.other)
        XCTAssertEqual(c.opened, [])
        XCTAssertTrue(pillShown(c))
    }

    // iOS lets the keyboard open nothing and record nothing then.
    func test_withoutFullAccess_theToolsSaySo() {
        let c = makeController()
        c.fullAccess = false
        for tool in [IdleTool.voice, .settings, .savedWords] {
            c.idleToolTapped(tool)
            let card = c.view.allDescendants(ofType: ForgetCardView.self).first
            XCTAssertTrue(isShown(card), "\(tool)")
            XCTAssertEqual(card?.noticeMessage, VoiceCopy.needsFullAccess)
            c.letterTapped(UIButton()) // any key ends it
            XCTAssertFalse(isShown(card), "\(tool)")
        }
        XCTAssertEqual(c.opened, [])
        XCTAssertEqual(recognizer.calls, [])
    }

    func test_withoutFullAccess_theLookStillChanges() {
        let c = makeController()
        c.fullAccess = false
        c.idleToolTapped(.appearance)
        XCTAssertFalse(isShown(c.view.allDescendants(ofType: ForgetCardView.self).first))
    }

    // One row in English, and the emoji panel: the message has a row to sit in.
    func test_withoutFullAccess_theMessageShowsInEveryLayout() {
        let c = makeController()
        c.fullAccess = false
        func noticeHeight() -> CGFloat {
            c.view.frame = CGRect(x: 0, y: 0, width: 375, height: c.keyboardHeightConstant ?? 0)
            c.view.layoutIfNeeded()
            return c.view.allDescendants(ofType: ForgetCardView.self).first?.noticeFrame.height ?? 0
        }
        c.idleToolTapped(.voice)
        XCTAssertGreaterThan(noticeHeight(), 30)
        c.toggleEnglishTapped()
        defer { c.toggleEnglishTapped() }
        c.idleToolTapped(.voice)
        XCTAssertGreaterThan(noticeHeight(), 30)
        c.emojiTapped()
        c.idleToolTapped(.voice)
        XCTAssertGreaterThan(noticeHeight(), 30)
    }

    func test_theTimeReadsLikeAClock() {
        XCTAssertEqual(VoiceRecorderView.timeText(4), "0:04")
        XCTAssertEqual(VoiceRecorderView.timeText(75), "1:15")
    }
}
