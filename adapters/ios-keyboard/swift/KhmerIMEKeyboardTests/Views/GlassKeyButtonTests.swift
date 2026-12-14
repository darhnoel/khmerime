import XCTest
import UIKit
@testable import KhmerIMEKeyboard

final class GlassKeyButtonTests: XCTestCase {

    // MARK: - icon visibility

    // English Shift swaps a laid-out text key (✦) to an SF Symbol. UIKit adds the
    // new image view at the back, under the frosted blur, which hid the arrow on
    // device. The blur must stay the bottom-most subview.
    func test_imageAddedAfterLayout_staysAboveTheFrostedBackground() {
        let btn = GlassKeyButton(frame: CGRect(x: 0, y: 0, width: 60, height: 44))
        btn.setTitle("✦", for: .normal)
        btn.layoutIfNeeded()

        btn.setTitle(nil, for: .normal)
        btn.setImage(UIImage(systemName: "shift"), for: .normal)
        btn.layoutIfNeeded()

        let blurIndex = btn.subviews.firstIndex { $0 is UIVisualEffectView }
        let imageIndex = btn.subviews.firstIndex { $0 === btn.imageView }
        XCTAssertNotNil(blurIndex)
        XCTAssertNotNil(imageIndex)
        XCTAssertLessThan(blurIndex ?? .max, imageIndex ?? .min,
            "the blur must sit behind the icon, not cover it")
    }

    // MARK: - rapid-tap registration

    // Verifies that every touchesBegan fires onPress, regardless of whether
    // a previous touch is still active. UIKit only delivers overlapping touches
    // to a view when isMultipleTouchEnabled = true; without it the second tap
    // is silently dropped by UIKit before touchesBegan is even called.
    func test_isMultipleTouchEnabled_allowsEveryTouchToFireOnPress() {
        let btn = GlassKeyButton()
        XCTAssertTrue(btn.isMultipleTouchEnabled,
            "isMultipleTouchEnabled must be true — rapid taps where the second " +
            "touch begins before the first ends are silently dropped otherwise")
    }

    func test_secondTouchesBegan_whileFirstStillActive_firesOnPressAgain() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)
        var count = 0
        btn.onPress = { count += 1 }

        btn.touchesBegan(Set(), with: nil)   // first touch down
        btn.touchesBegan(Set(), with: nil)   // second touch before first lifts

        XCTAssertEqual(count, 2,
            "each touchesBegan must fire onPress — rapid overlapping taps must both register")
    }

    func test_touchesBegan_performsOneSystemInputFeedback() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)
        var feedbackCount = 0
        btn.configureInputFeedbackForTesting { feedbackCount += 1 }

        btn.touchesBegan(Set(), with: nil)
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(feedbackCount, 1)
    }

    // The press animation scales the button to 92%. UIKit hit-tests through the
    // scaled geometry, so a re-tap landing in the outer "dead ring" (inside the
    // layout frame but outside the shrunken visual) is routed past the button and
    // touchesBegan never fires. This is why every other rapid tap is dropped.
    // The button must claim touches across its full un-squished frame.
    func test_squishedButton_stillReceivesTouchInOuterRing() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let btn = GlassKeyButton(frame: CGRect(x: 0, y: 0, width: 40, height: 44))
        container.addSubview(btn)
        // Simulate the mid-press squished state (release animation still running).
        btn.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)

        // A point inside the layout frame (x < 40) but outside the 92%-scaled
        // visual — exactly where a fast re-tap is currently dropped.
        let deadRingPoint = CGPoint(x: 39, y: 22)
        let hit = container.hitTest(deadRingPoint, with: nil)

        XCTAssertTrue(hit === btn,
            "a rapid re-tap landing in the squished button's outer ring must still hit the button — " +
            "otherwise every other fast tap is silently dropped")
    }

    // MARK: - press squish

    func test_touchesBegan_squishesButtonToNinetyTwoPercent() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)

        btn.touchesBegan(Set(), with: nil)

        XCTAssertEqual(btn.transform.a, 0.92, accuracy: 0.01,
            "full press must shrink button to 92% (1 - 0.08)")
    }

    // MARK: - key preview popup events

    func test_previewableKey_showsPreviewOnTouchBeganAndHidesOnTouchEnded() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)
        btn.previewLabel = "A"
        var events: [(keyIsSource: Bool, label: String?)] = []
        btn.onPreviewChanged = { key, label in
            events.append((key === btn, label))
        }

        btn.touchesBegan(Set(), with: nil)
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(events.count, 2)
        XCTAssertTrue(events[0].keyIsSource)
        XCTAssertEqual(events[0].label, "A")
        XCTAssertTrue(events[1].keyIsSource)
        XCTAssertNil(events[1].label)
    }

    func test_previewableKey_hidesPreviewOnTouchCancelled() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)
        btn.previewLabel = "A"
        var labels: [String?] = []
        btn.onPreviewChanged = { _, label in labels.append(label) }

        btn.touchesBegan(Set(), with: nil)
        btn.touchesCancelled(Set(), with: nil)

        XCTAssertEqual(labels.count, 2)
        XCTAssertEqual(labels[0], "A")
        XCTAssertNil(labels[1])
    }

    func test_nonPreviewableKeyDoesNotEmitPreviewEvents() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)
        var labels: [String?] = []
        btn.onPreviewChanged = { _, label in labels.append(label) }

        btn.touchesBegan(Set(), with: nil)
        btn.touchesEnded(Set(), with: nil)

        XCTAssertTrue(labels.isEmpty)
    }

    // MARK: - release restore

    func test_touchesEnded_restoresTransformToIdentity() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)

        btn.touchesBegan(Set(), with: nil)
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(btn.transform.a, 1.0, accuracy: 0.001,
            "release must restore button scale to 1.0")
    }

    func test_touchesCancelled_restoresTransformToIdentity() {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)

        btn.touchesBegan(Set(), with: nil)
        btn.touchesCancelled(Set(), with: nil)

        XCTAssertEqual(btn.transform.a, 1.0, accuracy: 0.001,
            "cancelled touch must restore button scale to 1.0")
    }

    // MARK: - real glass blur

    func test_hasBlurViewSubview() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        XCTAssertNotNil(
            btn.subviews.first { $0 is UIVisualEffectView },
            "GlassKeyButton must contain a UIVisualEffectView — real Metal blur, not flat backgroundColor"
        )
    }

    func test_blurView_fillsBoundsAfterLayout() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        let blurView = btn.subviews.compactMap { $0 as? UIVisualEffectView }.first!
        XCTAssertEqual(blurView.frame, btn.bounds)
    }

    func test_blurView_cornerRadiusMatchesGlassProportion() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        let blurView = btn.subviews.compactMap { $0 as? UIVisualEffectView }.first!
        let expected = GlassColorSpec.keyCornerRadius(height: 44)
        XCTAssertEqual(blurView.layer.cornerRadius, expected, accuracy: 0.01,
            "blur view corner radius must follow glass proportion (height * 0.22)")
    }

    // MARK: - press color feedback

    func test_touchesBegan_setsBackgroundToPressedColor() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        btn.touchesBegan(Set(), with: nil)

        var alpha: CGFloat = 0
        (btn.backgroundColor ?? .clear).getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertGreaterThanOrEqual(alpha, 200.0/255.0,
            "pressed key must show a clearly visible tint")
    }

    func test_touchesEnded_revertsBackgroundToTransparentWhenInactive() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        btn.touchesBegan(Set(), with: nil)
        btn.touchesEnded(Set(), with: nil)

        var alpha: CGFloat = 0
        (btn.backgroundColor ?? .clear).getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertEqual(alpha, 0, accuracy: 0.01,
            "releasing an inactive key must restore transparency")
    }

    func test_touchesCancelled_revertsBackgroundToTransparentWhenInactive() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        btn.touchesBegan(Set(), with: nil)
        btn.touchesCancelled(Set(), with: nil)

        var alpha: CGFloat = 0
        (btn.backgroundColor ?? .clear).getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertEqual(alpha, 0, accuracy: 0.01,
            "cancelling touch on an inactive key must restore transparency")
    }

    func test_touchesEnded_revertsBackgroundToActiveColorWhenGlassActive() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.isGlassActive = true
        btn.layoutIfNeeded()

        btn.touchesBegan(Set(), with: nil)
        btn.touchesEnded(Set(), with: nil)

        var alpha: CGFloat = 0
        (btn.backgroundColor ?? .clear).getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertGreaterThanOrEqual(alpha, 230.0/255.0,
            "releasing an active key (e.g. EN/✦) must restore its near-opaque active fill, not transparency")
    }

    func test_inactive_backgroundIsTransparent() {
        let btn = GlassKeyButton()
        btn.frame = CGRect(x: 0, y: 0, width: 40, height: 44)
        btn.layoutIfNeeded()

        var alpha: CGFloat = 0
        (btn.backgroundColor ?? .clear).getRed(nil, green: nil, blue: nil, alpha: &alpha)
        XCTAssertEqual(alpha, 0, accuracy: 0.01,
            "inactive button background must be transparent — UIVisualEffectView provides the glass depth")
    }

    // MARK: - lifetime

    func test_pressAnimatorDoesNotRetainButton() {
        weak var weakButton: GlassKeyButton?

        autoreleasepool {
            var button: GlassKeyButton? = GlassKeyButton()
            button?.configureForTesting(runner: synchronousRunner)
            button?.touchesBegan(Set(), with: nil)
            weakButton = button
            button = nil
        }

        XCTAssertNil(weakButton,
            "GlassKeyButton must not be retained by its press animator closure")
    }

    // MARK: - hinted keys (digits on long-press of Q–P)

    // A hinted key's tap waits for touch-up, so a hold can insert the hint instead.
    func test_hintedKey_tapFiresOnTouchUp() {
        let (btn, scheduler) = makeHintedKey(hint: "១")
        var presses = 0
        var hints: [String] = []
        btn.onPress = { presses += 1 }
        btn.onHintLongPress = { hints.append($0) }

        btn.touchesBegan(Set(), with: nil)
        XCTAssertEqual(presses, 0, "a hinted key sends nothing on touch-down")

        btn.touchesEnded(Set(), with: nil)
        XCTAssertEqual(presses, 1)
        XCTAssertEqual(hints, [])
        XCTAssertTrue(scheduler.isCancelled, "the release cancels the hold")
    }

    func test_hintedKey_longPressInsertsDigitOnly() {
        let (btn, scheduler) = makeHintedKey(hint: "១")
        var presses = 0
        var hints: [String] = []
        btn.onPress = { presses += 1 }
        btn.onHintLongPress = { hints.append($0) }

        btn.touchesBegan(Set(), with: nil)
        XCTAssertEqual(scheduler.delay, GlassKeyButton.hintHoldDuration)
        XCTAssertEqual(GlassKeyButton.hintHoldDuration, 0.35, accuracy: 0.0001)
        scheduler.fire()
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(hints, ["១"])
        XCTAssertEqual(presses, 0, "the release after a hold sends nothing")
    }

    func test_hintedKey_tapThenNextKeyDown_keepsOrder() {
        let (q, _) = makeHintedKey(hint: "១")
        let (w, _) = makeHintedKey(hint: "២")
        var sent: [String] = []
        q.onPress = { sent.append("q") }
        w.onPress = { sent.append("w") }

        q.touchesBegan(Set(), with: nil)
        w.touchesBegan(Set(), with: nil)
        q.touchesEnded(Set(), with: nil)
        w.touchesEnded(Set(), with: nil)

        XCTAssertEqual(sent, ["q", "w"])
    }

    // A plain key's touch-down also sends the held hinted key's letter first.
    func test_hintedKey_thenPlainKeyDown_sendsHeldLetterFirst() {
        let (q, scheduler) = makeHintedKey(hint: "១")
        let a = GlassKeyButton()
        a.configureForTesting(runner: synchronousRunner)
        var sent: [String] = []
        q.onPress = { sent.append("q") }
        q.onHintLongPress = { sent.append($0) }
        a.onPress = { sent.append("a") }

        q.touchesBegan(Set(), with: nil)
        a.touchesBegan(Set(), with: nil)
        scheduler.fire()
        q.touchesEnded(Set(), with: nil)
        a.touchesEnded(Set(), with: nil)

        XCTAssertEqual(sent, ["q", "a"], "a flushed tap cancels the hold")
    }

    func test_hintedKey_previewShowsTheHintDuringTheHold() {
        let (btn, scheduler) = makeHintedKey(hint: "១")
        btn.previewLabel = "Q"
        btn.onHintLongPress = { _ in }
        var labels: [String?] = []
        btn.onPreviewChanged = { _, label in labels.append(label) }

        btn.touchesBegan(Set(), with: nil)
        scheduler.fire()
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(labels, ["Q", "១", nil])
    }

    func test_hintedKey_cancelledTouchSendsNothing() {
        let (btn, scheduler) = makeHintedKey(hint: "១")
        var presses = 0
        btn.onPress = { presses += 1 }

        btn.touchesBegan(Set(), with: nil)
        btn.touchesCancelled(Set(), with: nil)

        XCTAssertEqual(presses, 0)
        XCTAssertTrue(scheduler.isCancelled)
    }

    func test_hintedKey_drawsTheHint() {
        let (btn, _) = makeHintedKey(hint: "១")
        btn.frame = CGRect(x: 0, y: 0, width: 32, height: 44)
        btn.layoutIfNeeded()

        let hintLabel = btn.subviews.compactMap { $0 as? UILabel }.first { $0.text == "១" }
        XCTAssertNotNil(hintLabel)
        XCTAssertFalse(hintLabel?.isHidden ?? true)

        btn.hint = nil
        XCTAssertTrue(hintLabel?.isHidden ?? false, "a key without a hint shows none")
    }

    // A mark key: a tap shorter than the hold types the letter, not the mark.
    func test_markKey_slowTapUnder350ms_typesTheLetter() {
        let (btn, scheduler) = makeHintedKey(hint: "៘")
        var typed: [String] = []
        btn.onPress = { typed.append("h") }
        btn.onHintLongPress = { typed.append($0) }

        btn.touchesBegan(Set(), with: nil)
        // 340 ms: the 350 ms hold has not fired yet.
        XCTAssertLessThan(0.34, scheduler.delay ?? 0)
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(typed, ["h"])
        XCTAssertTrue(scheduler.isCancelled)
    }

    func test_markKey_holdTypesTheBareMark() {
        let (btn, scheduler) = makeHintedKey(hint: "៌")
        var typed: [String] = []
        btn.onPress = { typed.append("z") }
        btn.onHintLongPress = { typed.append($0) }

        btn.touchesBegan(Set(), with: nil)
        scheduler.fire()
        btn.touchesEnded(Set(), with: nil)

        XCTAssertEqual(typed, ["៌"])
    }

    func test_hintAccessibilityLabel_isACustomActionThatInsertsTheHint() {
        let (btn, _) = makeHintedKey(hint: "៘")
        XCTAssertNil(btn.accessibilityCustomActions, "no label, no action")

        btn.hintAccessibilityLabel = "Khmer sign beyyal"
        var typed: [String] = []
        btn.onHintLongPress = { typed.append($0) }
        let action = btn.accessibilityCustomActions?.first
        XCTAssertEqual(action?.name, "Khmer sign beyyal")
        _ = action.flatMap { $0.actionHandler?($0) }
        XCTAssertEqual(typed, ["៘"])

        btn.hint = nil
        XCTAssertNil(btn.accessibilityCustomActions, "a key without a hint offers no action")
    }

    // A tall combining mark's ink rises above the font's line box. The hint's frame is the ink,
    // so it stays inside the key whatever the line box does.
    func test_tallMark_inkStaysInsideTheKey() {
        let (btn, _) = makeHintedKey(hint: "៌")
        btn.frame = CGRect(x: 0, y: 0, width: 32, height: 44)
        btn.layoutIfNeeded()

        let ink = btn.hintInkFrame
        XCTAssertNotNil(ink)
        XCTAssertTrue(btn.bounds.contains(ink ?? .null))
        XCTAssertEqual(ink?.minY ?? 0, HintFit.margin, accuracy: 0.01, "the ink sits flush under the top margin")
        XCTAssertEqual(ink?.maxX ?? 0, 32 - HintFit.margin, accuracy: 0.01, "and flush inside the right margin")
    }

    // MARK: - helpers

    private func makeHintedKey(hint: String) -> (GlassKeyButton, ManualHoldScheduler) {
        let btn = GlassKeyButton()
        btn.configureForTesting(runner: synchronousRunner)
        btn.configureInputFeedbackForTesting {}
        let scheduler = ManualHoldScheduler()
        btn.holdScheduler = scheduler.schedule
        btn.hint = hint
        return (btn, scheduler)
    }

    private var synchronousRunner: AnimatorRunner {
        { _, to, _, onUpdate in onUpdate(to) }
    }
}

// Records the hold the key schedules; the test fires it.
private final class ManualHoldScheduler {
    private(set) var delay: TimeInterval?
    private(set) var isCancelled = false
    private var work: (() -> Void)?

    func schedule(_ delay: TimeInterval, _ work: @escaping () -> Void) -> () -> Void {
        self.delay = delay
        self.work = work
        isCancelled = false
        return { [weak self] in
            self?.isCancelled = true
            self?.work = nil
        }
    }

    func fire() {
        let pending = work
        work = nil
        pending?()
    }
}
