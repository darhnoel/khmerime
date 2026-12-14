import UIKit

class GlassKeyButton: UIButton {
    // Max depth of the press-squish: the button shrinks to (1 - pressScaleDepth)
    // of its size at full press. Exposed so point(inside:) can compensate for the
    // hit-test dead ring the scale would otherwise create (see point(inside:with:)).
    static let pressScaleDepth: CGFloat = 0.08

    private static let keyHapticGenerator: UIImpactFeedbackGenerator = {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        return generator
    }()

    var isGlassActive = false {
        didSet { updateGlassAppearance() }
    }

    // The resting look: dimmed, while the key's area routes its touches elsewhere.
    var isResting = false {
        didSet { updateGlassAppearance() }
    }

    // Fires on every touchesBegan (touch-up on a hinted key), bypassing UIControl's
    // single-touch tracking. Use this instead of addTarget(for: .touchDown) for keys that must
    // register every rapid tap even when two touches physically overlap.
    var onPress: (() -> Void)?
    var previewLabel: String?
    var onPreviewChanged: ((GlassKeyButton, String?) -> Void)?

    // A small glyph in the top-right corner (the digits on Q-P, the marks on A-M). A hinted key sends
    // its tap on touch-up; a hold of `hintHoldDuration` hands the hint to `onHintLongPress`
    // instead, and the touch-up then sends nothing.
    var hint: String? {
        didSet { updateHintLabel() }
    }
    var onHintLongPress: ((String) -> Void)?
    // VoiceOver reads the hint through a custom action named by this label (the marks carry
    // their Unicode names); the action inserts the hint like a hold does.
    var hintAccessibilityLabel: String? {
        didSet { updateHintAccessibility() }
    }
    static let hintHoldDuration: TimeInterval = 0.35

    // Schedules the hold and returns its cancel. Swappable for tests.
    typealias HoldScheduler = (_ delay: TimeInterval, _ work: @escaping () -> Void) -> () -> Void
    var holdScheduler: HoldScheduler = { delay, work in
        let item = DispatchWorkItem(block: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }

    // The hinted key whose tap waits for touch-up. Any key's touch-down sends it first, so fast
    // typing across Q–P keeps the letters in the order they were pressed.
    private static weak var deferredTapKey: GlassKeyButton?
    private var hasDeferredTap = false
    private var cancelHold: (() -> Void)?
    private var hintLabel: HintLabel?
    private var hintFit: HintFit.Result?
    private var hintFitKey: (hint: String, size: CGSize)?

    private var isPressed = false
    private var isPreviewVisible = false
    private var pressAnimator: GlassKeyPressAnimator?
    private var inputFeedbackForTesting: (() -> Void)?

    private lazy var blurView: UIVisualEffectView = {
        let v = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
        v.isUserInteractionEnabled = false
        insertSubview(v, at: 0)
        return v
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
    }

    // Inject a synchronous runner for testing before any touch event fires.
    func configureForTesting(runner: @escaping AnimatorRunner) {
        pressAnimator = GlassKeyPressAnimator(
            onUpdate: { [weak self] squish in self?.applySquish(squish) },
            runner: runner
        )
    }

    func configureInputFeedbackForTesting(_ performFeedback: @escaping () -> Void) {
        inputFeedbackForTesting = performFeedback
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        Self.sendDeferredTap()
        performKeyPressFeedback()
        showPreviewIfNeeded()
        if hint != nil {
            deferTap()
        } else {
            onPress?()
        }
        super.touchesBegan(touches, with: event)
        ensurePressAnimator().press()
        isPressed = true
        updateGlassAppearance()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        ensurePressAnimator().release()
        isPressed = false
        updateGlassAppearance()
        sendOwnDeferredTap()
        hidePreviewIfNeeded()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        ensurePressAnimator().release()
        isPressed = false
        updateGlassAppearance()
        dropDeferredTap()
        hidePreviewIfNeeded()
    }

    // MARK: - Hinted keys

    private static func sendDeferredTap() {
        deferredTapKey?.sendOwnDeferredTap()
    }

    private func deferTap() {
        dropDeferredTap()
        hasDeferredTap = true
        Self.deferredTapKey = self
        cancelHold = holdScheduler(Self.hintHoldDuration) { [weak self] in self?.fireHint() }
    }

    private func sendOwnDeferredTap() {
        let pending = hasDeferredTap
        dropDeferredTap()
        if pending { onPress?() }
    }

    private func dropDeferredTap() {
        cancelHold?()
        cancelHold = nil
        hasDeferredTap = false
        if Self.deferredTapKey === self { Self.deferredTapKey = nil }
    }

    // The hold: the preview shows the hint, the hint goes in, and the release sends nothing.
    private func fireHint() {
        cancelHold = nil
        guard hasDeferredTap, let hint else { return }
        dropDeferredTap()
        if isPreviewVisible { onPreviewChanged?(self, hint) }
        onHintLongPress?(hint)
    }

    private func updateHintLabel() {
        updateHintAccessibility()
        guard let hint else {
            hintLabel?.isHidden = true
            return
        }
        let label = hintLabel ?? makeHintLabel()
        label.text = hint
        label.isHidden = false
        setNeedsLayout()
    }

    private func updateHintAccessibility() {
        guard hint != nil, let name = hintAccessibilityLabel, !name.isEmpty else {
            accessibilityCustomActions = nil
            return
        }
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: name) { [weak self] _ in
                guard let self, let hint = self.hint else { return false }
                self.onHintLongPress?(hint)
                return true
            }
        ]
    }

    private func makeHintLabel() -> HintLabel {
        let label = HintLabel()
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        addSubview(label)
        hintLabel = label
        updateHintColor()
        return label
    }

    // The hint keeps the standard size when its ink fits the hint box and shrinks until it
    // does. The label's frame is the ink, set flush under the key's top margin and inside its
    // right margin, so nothing of the glyph reaches past the key's edge.
    private func layoutHintLabel() {
        guard let hintLabel, !hintLabel.isHidden, let hint, bounds.width > 0, bounds.height > 0 else { return }
        if hintFitKey?.hint != hint || hintFitKey?.size != bounds.size {
            hintFit = HintFit.fit(text: hint, baseSize: GlassColorSpec.keyHintFontSize, keySize: bounds.size)
            hintFitKey = (hint, bounds.size)
        }
        guard let fit = hintFit else { return }
        hintLabel.show(hint, fit: fit)
        hintLabel.frame = CGRect(
            x: bounds.width - HintFit.margin - fit.ink.width,
            y: HintFit.margin,
            width: fit.ink.width,
            height: fit.ink.height
        )
        bringSubviewToFront(hintLabel)
    }

    // Where the hint's glyph is drawn, in the key's coordinates: nil with no hint shown.
    var hintInkFrame: CGRect? {
        guard let hintLabel, !hintLabel.isHidden else { return nil }
        return CGRect(origin: hintLabel.frame.origin, size: hintLabel.ink.size)
    }

    // The hint label's frame, which holds exactly the ink.
    var hintFrame: CGRect? {
        guard let hintLabel, !hintLabel.isHidden else { return nil }
        return hintLabel.frame
    }

    // The point size the hint is drawn at: the standard hint size, or less if it had to shrink.
    var hintFontSize: CGFloat? {
        guard let hintLabel, !hintLabel.isHidden else { return nil }
        return hintLabel.font.pointSize
    }

    private func updateHintColor() {
        hintLabel?.textColor = GlassColorSpec.keyHintTextColor(isDark: traitCollection.userInterfaceStyle == .dark)
    }

    // The press animation scales the button down to (1 - pressScaleDepth). UIKit
    // hit-tests through that scaled geometry, shrinking the touchable area and
    // leaving a dead ring around the edge where rapid re-taps are dropped (every
    // other fast tap misses). Expand the hit region to cover the full un-squished
    // frame so a touch landing anywhere over the key's layout area still registers,
    // even mid-squish. The margin is the exact inverse of the max scale, so at rest
    // the overlap into the 6pt inter-key gap stays under ~2pt — well clear of
    // neighbours.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let minScale = 1 - Self.pressScaleDepth
        let marginFraction = 0.5 / minScale - 0.5
        let expanded = bounds.insetBy(
            dx: -bounds.width * marginFraction,
            dy: -bounds.height * marginFraction
        )
        if expanded.contains(point) { return true }
        // A touch between keys that the key area routes here (nearest key) is
        // also "inside", so touchUpInside still fires for 123 / space / ⏎.
        guard let area = keyArea else { return false }
        return area.nearestKey(to: convert(point, to: area)) === self
    }

    private var keyArea: KeyAreaView? {
        var current = superview
        while let view = current {
            if let area = view as? KeyAreaView { return area }
            current = view.superview
        }
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateBlurViewLayout()
        layoutHintLabel()
        updateGlassAppearance()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateGlassAppearance()
        updateHintColor()
    }

    private func ensurePressAnimator() -> GlassKeyPressAnimator {
        if let existing = pressAnimator { return existing }
        let animator = GlassKeyPressAnimator { [weak self] squish in
            self?.applySquish(squish)
        }
        pressAnimator = animator
        return animator
    }

    private func performKeyPressFeedback() {
        if let inputFeedbackForTesting {
            inputFeedbackForTesting()
            return
        }
        UIDevice.current.playInputClick()
        Self.keyHapticGenerator.impactOccurred(intensity: 0.5)
        Self.keyHapticGenerator.prepare()
    }

    private func applySquish(_ squish: CGFloat) {
        let scale = 1 - squish * Self.pressScaleDepth
        transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    private func showPreviewIfNeeded() {
        guard let previewLabel else { return }
        isPreviewVisible = true
        onPreviewChanged?(self, previewLabel)
    }

    private func hidePreviewIfNeeded() {
        guard isPreviewVisible else { return }
        isPreviewVisible = false
        onPreviewChanged?(self, nil)
    }

    private func updateBlurViewLayout() {
        let radius = GlassColorSpec.keyCornerRadius(height: bounds.height)
        blurView.frame = bounds
        // Keep the frost behind everything: an image set after first layout (the
        // English Shift icon) is added at the back by UIKit and would sit under it.
        if subviews.first !== blurView { sendSubviewToBack(blurView) }
        blurView.layer.cornerRadius = radius
        blurView.clipsToBounds = true
    }

    private func updateGlassAppearance() {
        KeyStyle.updateGlassAppearance(self, isActive: isGlassActive, isPressed: isPressed, isResting: isResting)
    }
}

enum KeyStyle {
    // A resting key (the ✦ key while a word is typed) keeps its fill and border; its glyph dims.
    private static let restingAlpha: CGFloat = 0.35

    static func applyLetter(_ btn: UIButton, isIPad: Bool = false) {
        applyGlass(btn, isIPad: isIPad)
        btn.titleLabel?.font = .systemFont(ofSize: isIPad ? 20 : 17)
        btn.setTitleColor(.label, for: .normal)
    }

    static func applySymbol(_ btn: UIButton, isIPad: Bool = false) {
        applyGlass(btn, isIPad: isIPad)
        btn.titleLabel?.font = .systemFont(ofSize: isIPad ? 20 : 17)
        btn.setTitleColor(.label, for: .normal)
    }

    static func applySpecial(_ btn: UIButton, isIPad: Bool = false, isActive: Bool = false) {
        if let glassButton = btn as? GlassKeyButton {
            glassButton.isGlassActive = isActive
        }
        applyGlass(btn, isIPad: isIPad)
        btn.titleLabel?.font = .systemFont(ofSize: isIPad ? 17 : 15, weight: .medium)
    }

    private static func applyGlass(_ btn: UIButton, isIPad _: Bool) {
        updateGlassAppearance(btn, isActive: (btn as? GlassKeyButton)?.isGlassActive ?? false)
        btn.layer.borderWidth = 1
        btn.layer.shadowOpacity = 0
        btn.layer.masksToBounds = false
    }

    fileprivate static func updateGlassAppearance(_ btn: UIButton, isActive: Bool, isPressed: Bool = false, isResting: Bool = false) {
        let isDark = btn.traitCollection.userInterfaceStyle == .dark
        // Pressed always wins while held, regardless of active/toggle state.
        // Active state uses flat opaque fill so EN/✦ buttons stand out clearly.
        // Inactive state is transparent — the blurView behind provides glass depth.
        btn.backgroundColor = isPressed
            ? GlassColorSpec.pressedBackground(isDark: isDark)
            : isActive
                ? GlassColorSpec.toggleActiveBackground(isDark: isDark)
                : .clear
        let textColor = isActive ? GlassColorSpec.toggleActiveTextColor() : UIColor.label
        btn.setTitleColor(isResting ? textColor.withAlphaComponent(restingAlpha) : textColor, for: .normal)
        btn.tintColor = isActive ? GlassColorSpec.toggleActiveTextColor() : .label  // SF Symbol keys (globe, shift)
        btn.layer.cornerRadius = GlassColorSpec.keyCornerRadius(height: btn.bounds.height)
        btn.layer.borderColor = GlassColorSpec.borderColor(isDark: isDark).cgColor
    }
}
