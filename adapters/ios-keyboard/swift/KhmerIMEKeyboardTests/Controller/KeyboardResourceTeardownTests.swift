import UIKit
import XCTest
@testable import KhmerIMEKeyboard

final class KeyboardResourceTeardownTests: XCTestCase {
    func test_releaseInteractionsClearsCallbacksTargetsAndGesturesRecursively() {
        let target = TeardownTarget()
        let root = UIView()
        let nested = UIView()
        root.addSubview(nested)

        let key = GlassKeyButton()
        key.onPress = {}
        key.onPreviewChanged = { _, _ in }
        key.onHintLongPress = { _ in }
        key.addTarget(target, action: #selector(TeardownTarget.action), for: .touchUpInside)
        nested.addSubview(key)

        let backspace = BackspaceButton()
        backspace.onTap = {}
        backspace.onHoldFire = {}
        backspace.onHoldEnd = {}
        nested.addSubview(backspace)

        // The globe is now a plain button wired via addTarget on .allTouchEvents
        // (next-keyboard handling); teardown must drop that target.
        let globe = GlassKeyButton()
        globe.tag = globeKeyViewTag
        globe.addTarget(target, action: #selector(TeardownTarget.action), for: .allTouchEvents)
        nested.addSubview(globe)

        let gestureHost = UIView()
        gestureHost.addGestureRecognizer(UITapGestureRecognizer(target: target, action: #selector(TeardownTarget.action)))
        nested.addSubview(gestureHost)

        let strip = StripView()
        strip.onKhmerRowTapped = {}
        strip.onKhmerRowLongPressed = {}
        strip.onSegmentFocused = { _ in }
        nested.addSubview(strip)

        let candidateRow = CandidateRowView()
        candidateRow.onCandidateSelected = { _ in }
        candidateRow.onSavedWordLongPress = { _, _ in }
        candidateRow.onIdleRowLongPressed = {}
        nested.addSubview(candidateRow)

        let wheel = PhraseWheelView()
        wheel.onPhraseSelected = { _ in }
        wheel.onPhraseCommitted = { _ in }
        wheel.onSavedWordLongPress = { _, _ in }
        nested.addSubview(wheel)

        let rootView = KeyboardRootView(
            metrics: KeyboardLayoutMetrics(device: .phone),
            stripView: StripView(),
            qwertyView: UIView(),
            numericView: UIView(),
            symbolsView: UIView(),
            candidateRowView: CandidateRowView()
        )
        rootView.onSavedForgetRequest = { _, _ in }
        rootView.forgetCardView.onForget = {}
        rootView.forgetCardView.onDismiss = {}
        rootView.forgetCardView.onUndo = {}
        nested.addSubview(rootView)

        KeyboardResourceTeardown.releaseInteractions(in: root)

        XCTAssertNil(key.onPress)
        XCTAssertNil(key.onPreviewChanged)
        XCTAssertNil(key.onHintLongPress)
        XCTAssertNil(key.actions(forTarget: target, forControlEvent: .touchUpInside))
        XCTAssertNil(backspace.onTap)
        XCTAssertNil(backspace.onHoldFire)
        XCTAssertNil(backspace.onHoldEnd)
        XCTAssertNil(globe.actions(forTarget: target, forControlEvent: .allTouchEvents))
        XCTAssertTrue(gestureHost.gestureRecognizers?.isEmpty ?? true)
        XCTAssertNil(strip.onKhmerRowTapped)
        XCTAssertNil(strip.onKhmerRowLongPressed)
        XCTAssertNil(strip.onSegmentFocused)
        XCTAssertNil(candidateRow.onCandidateSelected)
        XCTAssertNil(candidateRow.onSavedWordLongPress)
        XCTAssertNil(candidateRow.onIdleRowLongPressed)
        XCTAssertNil(wheel.onPhraseSelected)
        XCTAssertNil(wheel.onPhraseCommitted)
        XCTAssertNil(wheel.onSavedWordLongPress)
        XCTAssertNil(rootView.onSavedForgetRequest)
        XCTAssertNil(rootView.forgetCardView.onForget)
        XCTAssertNil(rootView.forgetCardView.onDismiss)
        XCTAssertNil(rootView.forgetCardView.onUndo)
    }

    func test_releaseCallbacksClearsEveryHandlerCallback() {
        let handler = KeyboardInputHandler(proxy: MockTextProxy(), session: KeyboardSession(), dispatcher: SynchronousDispatcher())
        handler.onTransition = { _ in }
        handler.onRender = { _, _ in }
        handler.onStripClear = {}
        handler.onEnglishModeChanged = { _ in }
        handler.onShiftChanged = { _ in }
        handler.onEnglishSuggestions = { _ in }
        handler.onSpellChanged = { _ in }
        handler.onNextWordRow = { _ in }

        KeyboardResourceTeardown.releaseCallbacks(of: handler)

        XCTAssertNil(handler.onTransition)
        XCTAssertNil(handler.onRender)
        XCTAssertNil(handler.onStripClear)
        XCTAssertNil(handler.onEnglishModeChanged)
        XCTAssertNil(handler.onShiftChanged)
        XCTAssertNil(handler.onEnglishSuggestions)
        XCTAssertNil(handler.onSpellChanged)
        XCTAssertNil(handler.onNextWordRow)
    }

    // The emoji views built on the first ☺ tap drop their callbacks with the rest.
    func test_releaseInteractionsClearsTheEmojiViewsCallbacks() {
        let root = UIView()
        let panel = EmojiPanelView(metrics: KeyboardLayoutMetrics(device: .phone), isIPad: false)
        panel.onEmoji = { _ in }
        panel.onABC = {}
        panel.backspaceKey.onTap = {}
        let bar = EmojiSearchBarView()
        bar.onTap = {}
        let field = EmojiSearchFieldView()
        field.onBack = {}
        [panel, bar, field].forEach { root.addSubview($0) }

        KeyboardResourceTeardown.releaseInteractions(in: root)

        XCTAssertNil(panel.onEmoji)
        XCTAssertNil(panel.onABC)
        XCTAssertNil(panel.backspaceKey.onTap)
        XCTAssertNil(bar.onTap)
        XCTAssertNil(field.onBack)
    }

    func test_releaseCallbacksClearsTheEmojiFlowsCallbacks() {
        let flow = EmojiFlow(router: RoutingTextProxy(app: MockTextProxy()), loader: { $0(nil) }, schedule: { $0() })
        flow.onChange = {}
        flow.currentDocument = { "field" }

        KeyboardResourceTeardown.releaseCallbacks(of: flow)

        XCTAssertNil(flow.onChange)
        XCTAssertNil(flow.currentDocument())
    }
}

private final class TeardownTarget: NSObject {
    @objc func action() {}
}
