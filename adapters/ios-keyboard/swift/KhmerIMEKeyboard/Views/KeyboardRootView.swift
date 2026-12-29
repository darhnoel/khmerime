import UIKit

protocol KeyboardStripDisplaying: AnyObject {
    func render(_ state: IosRenderState, romanBuffer: String, cursor: Int?)
    // The idle Khmer row 1: the pill of tools. `active` marks one segment; `onTap` gets the tool.
    func showIdleTools(appearance: KeyboardAppearance, active: IdleTool?, onTap: @escaping (IdleTool) -> Void)
    func clear()
}

// NOTE: input-click feedback is NOT wired here. KeyboardRootView is a plain UIView
// added as a subview of the controller's view; making it a UIInputView (or hosting
// it in one) breaks the custom keyboard layout. playInputClick routes through the
// controller's own UIInputView instead — see KeyboardViewController's
// UIInputViewAudioFeedback conformance.
final class KeyboardRootView: UIView {

    private let stripDisplay: KeyboardStripDisplaying
    private let candidateRowDisplay: KeyboardCandidateRowDisplaying
    private let qwertyView: UIView
    private let numericView: UIView
    private let symbolsView: UIView
    private let candidateRowView: UIView
    private let stripView: UIView
    // Spell mode: the spelling strip covers the strip's slot; the spelling keys cover the
    // candidate row's slot (their tab row) and the key area, so the keyboard keeps its height.
    let spellStripView = SpellStripView()
    let spellKeyAreaView: SpellKeyAreaView
    private var keyPreviewPopup: KeyPreviewPopupView?
    private weak var keyPreviewSourceKey: UIView?

    // A long-press on a ★ chip in the candidate row: the saved word and the chip's frame in this
    // view's space.
    var onSavedForgetRequest: ((PersonalWord, CGRect) -> Void)?
    // The Forget card and its notice, above everything else.
    let forgetCardView = ForgetCardView()
    // English between words: the idle tool pill, centred over the candidate row (the one
    // English row), so the globe is there in English too. Hidden in every other presentation.
    let englishToolPill = IdleToolPillView()
    // Voice typing: takes the tool pill's place, over row 1 in Khmer and the one row in English.
    let voiceRecorderView = VoiceRecorderView()
    private lazy var voiceOverStrip = voiceRecorderView.centerYAnchor.constraint(equalTo: stripView.centerYAnchor, constant: -0.25)
    private lazy var voiceOverCandidateRow = voiceRecorderView.centerYAnchor.constraint(equalTo: candidateRowView.centerYAnchor)
    // The emoji views, built on the first ☺ tap (installEmojiViews): the panel over the key
    // area, its search bar over row 2, and the search field over row 1.
    private(set) var emojiPanelView: EmojiPanelView?
    private(set) var emojiSearchBarView: EmojiSearchBarView?
    private(set) var emojiSearchFieldView: EmojiSearchFieldView?
    private(set) var emojiMode: EmojiMode = .closed
    private var keyboardState: KeyboardState = .qwerty
    private let keyAreaHeight: CGFloat

    // Height constraints for the two chrome rows. Driven by KeyboardChrome.Rows
    // so roman composition can reserve both rows while CharPick reserves only
    // the candidate row.
    let stripHeightConstraint: NSLayoutConstraint
    let candidateRowHeightConstraint: NSLayoutConstraint
    private let stripReservedHeight: CGFloat
    private let candidateRowReservedHeight: CGFloat

    init(
        metrics: KeyboardLayoutMetrics,
        stripView: UIView & KeyboardStripDisplaying,
        qwertyView: UIView,
        numericView: UIView,
        symbolsView: UIView,
        candidateRowView: UIView & KeyboardCandidateRowDisplaying
    ) {
        self.stripDisplay = stripView
        self.candidateRowDisplay = candidateRowView
        self.qwertyView = qwertyView
        self.numericView = numericView
        self.symbolsView = symbolsView
        self.candidateRowView = candidateRowView
        self.stripView = stripView
        self.spellKeyAreaView = SpellKeyAreaView(tabRowHeight: metrics.candidateRowHeight)
        self.stripReservedHeight = metrics.stripHeight
        self.candidateRowReservedHeight = metrics.candidateRowHeight
        self.stripHeightConstraint = stripView.heightAnchor.constraint(equalToConstant: metrics.stripHeight)
        self.candidateRowHeightConstraint = candidateRowView.heightAnchor.constraint(equalToConstant: metrics.candidateRowHeight)
        // The key area never changes size — it equals the keyboard height with the
        // chrome collapsed. Keys are bottom-pinned to this fixed height.
        let keyAreaHeight = metrics.idleKeyboardHeight
        self.keyAreaHeight = keyAreaHeight
        super.init(frame: .zero)

        backgroundColor = .clear
        for view in [stripView, candidateRowView, qwertyView, numericView, symbolsView, spellStripView, spellKeyAreaView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            stripView.topAnchor.constraint(equalTo: topAnchor),
            stripView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stripView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stripHeightConstraint,

            candidateRowView.topAnchor.constraint(equalTo: stripView.bottomAnchor),
            candidateRowView.leadingAnchor.constraint(equalTo: leadingAnchor),
            candidateRowView.trailingAnchor.constraint(equalTo: trailingAnchor),
            candidateRowHeightConstraint,

            // Key layers are bottom-anchored with a FIXED height (the key area is
            // always idleKeyboardHeight, in both idle and composing). They are NOT
            // pinned below the chrome, so collapsing/expanding the strip + candidate
            // row above them never moves or resizes the keys — only the chrome
            // animates. Required priority keeps the keys rigid; the 999 host height
            // absorbs any sub-pixel rounding during the animation.
            qwertyView.heightAnchor.constraint(equalToConstant: keyAreaHeight),
            qwertyView.leadingAnchor.constraint(equalTo: leadingAnchor),
            qwertyView.trailingAnchor.constraint(equalTo: trailingAnchor),
            qwertyView.bottomAnchor.constraint(equalTo: bottomAnchor),

            numericView.heightAnchor.constraint(equalToConstant: keyAreaHeight),
            numericView.leadingAnchor.constraint(equalTo: leadingAnchor),
            numericView.trailingAnchor.constraint(equalTo: trailingAnchor),
            numericView.bottomAnchor.constraint(equalTo: bottomAnchor),

            symbolsView.heightAnchor.constraint(equalToConstant: keyAreaHeight),
            symbolsView.leadingAnchor.constraint(equalTo: leadingAnchor),
            symbolsView.trailingAnchor.constraint(equalTo: trailingAnchor),
            symbolsView.bottomAnchor.constraint(equalTo: bottomAnchor),

            spellStripView.topAnchor.constraint(equalTo: stripView.topAnchor),
            spellStripView.bottomAnchor.constraint(equalTo: stripView.bottomAnchor),
            spellStripView.leadingAnchor.constraint(equalTo: leadingAnchor),
            spellStripView.trailingAnchor.constraint(equalTo: trailingAnchor),

            spellKeyAreaView.topAnchor.constraint(equalTo: candidateRowView.topAnchor),
            spellKeyAreaView.bottomAnchor.constraint(equalTo: bottomAnchor),
            spellKeyAreaView.leadingAnchor.constraint(equalTo: leadingAnchor),
            spellKeyAreaView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        englishToolPill.isHidden = true
        englishToolPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(englishToolPill)
        NSLayoutConstraint.activate([
            englishToolPill.centerXAnchor.constraint(equalTo: candidateRowView.centerXAnchor),
            englishToolPill.centerYAnchor.constraint(equalTo: candidateRowView.centerYAnchor),
        ])

        voiceRecorderView.isHidden = true
        voiceRecorderView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(voiceRecorderView)
        NSLayoutConstraint.activate([
            voiceRecorderView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            voiceRecorderView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            voiceOverStrip,
        ])

        forgetCardView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(forgetCardView)
        NSLayoutConstraint.activate([
            forgetCardView.topAnchor.constraint(equalTo: topAnchor),
            forgetCardView.bottomAnchor.constraint(equalTo: bottomAnchor),
            forgetCardView.leadingAnchor.constraint(equalTo: leadingAnchor),
            forgetCardView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        candidateRowView.onSavedWordLongPress = { [weak self, weak candidateRowView] word, chipFrame in
            guard let self, let candidateRowView else { return }
            self.onSavedForgetRequest?(word, candidateRowView.convert(chipFrame, to: self))
        }

        apply(.qwerty)
        setChromeRows(.none)   // appear collapsed; expands on first keystroke
    }

    required init?(coder: NSCoder) { fatalError("use init(metrics:stripView:qwertyView:numericView:symbolsView:candidateRowView:)") }

    // Applies exact chrome row heights. The caller animates layout and adjusts
    // the host height alongside these constraints.
    func setChromeRows(_ rows: KeyboardChrome.Rows) {
        switch rows {
        case .none:
            stripHeightConstraint.constant = 0
            candidateRowHeightConstraint.constant = 0
        case .stripOnly:
            stripHeightConstraint.constant = stripReservedHeight
            candidateRowHeightConstraint.constant = 0
        case .candidateOnly:
            stripHeightConstraint.constant = 0
            candidateRowHeightConstraint.constant = candidateRowReservedHeight
        case .stripAndCandidate:
            stripHeightConstraint.constant = stripReservedHeight
            candidateRowHeightConstraint.constant = candidateRowReservedHeight
        }
    }

    func apply(_ state: KeyboardState) {
        keyboardState = state
        let visibility = KeyboardLayerVisibility(state: state, emoji: emojiMode)
        qwertyView.isHidden = !visibility.showsQwerty
        numericView.isHidden = !visibility.showsNumeric
        symbolsView.isHidden = !visibility.showsSymbols
        candidateRowView.isHidden = !visibility.showsCandidateRow
        stripView.isHidden = !visibility.showsStrip
        spellStripView.isHidden = !visibility.showsSpell
        spellKeyAreaView.isHidden = !visibility.showsSpell
        emojiPanelView?.isHidden = !visibility.showsEmojiPanel
        emojiSearchBarView?.isHidden = !visibility.showsEmojiSearchBar
        emojiSearchFieldView?.isHidden = !visibility.showsEmojiSearchField
        if visibility.showsSpell || visibility.showsEmojiPanel { hideKeyPreview() }
    }

    // MARK: - Emoji

    // Adds the emoji views (once): the panel bottom-pinned over the key area, the search bar over
    // row 2, the search field over row 1. Below the Forget card and the key preview.
    func installEmojiViews(panel: EmojiPanelView, searchBar: EmojiSearchBarView, searchField: EmojiSearchFieldView) {
        guard emojiPanelView == nil else { return }
        emojiPanelView = panel
        emojiSearchBarView = searchBar
        emojiSearchFieldView = searchField
        for view in [panel, searchBar, searchField] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            insertSubview(view, belowSubview: englishToolPill)
        }
        NSLayoutConstraint.activate([
            panel.heightAnchor.constraint(equalToConstant: keyAreaHeight),
            panel.leadingAnchor.constraint(equalTo: leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: trailingAnchor),
            panel.bottomAnchor.constraint(equalTo: bottomAnchor),

            searchBar.topAnchor.constraint(equalTo: candidateRowView.topAnchor),
            searchBar.bottomAnchor.constraint(equalTo: candidateRowView.bottomAnchor),
            searchBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: trailingAnchor),

            searchField.topAnchor.constraint(equalTo: stripView.topAnchor),
            searchField.bottomAnchor.constraint(equalTo: stripView.bottomAnchor),
            searchField.leadingAnchor.constraint(equalTo: leadingAnchor),
            searchField.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        apply(keyboardState)
    }

    func setEmojiMode(_ mode: EmojiMode) {
        emojiMode = mode
        apply(keyboardState)
    }

    // The emoji panel's chrome: row 1 keeps the idle tool pill; the search bar covers row 2.
    func showEmojiPanelChrome(appearance: KeyboardAppearance, onTool: @escaping (IdleTool) -> Void) {
        englishToolPill.isHidden = true
        stripDisplay.showIdleTools(appearance: appearance, active: nil, onTap: onTool)
        candidateRowDisplay.clear()
    }

    // Emoji search: the query in the search field (row 1), the matching emoji in row 2.
    func showEmojiSearch(query: EmojiQueryDisplay, results: [String], onSelected: @escaping (String) -> Void) {
        englishToolPill.isHidden = true
        emojiSearchFieldView?.show(query)
        // Always the chip row (empty when nothing matches): never the phrase wheel.
        let items = results.map { QuickAccessItem($0, fontSize: 28) }
        candidateRowDisplay.showQuickAccess(items) { onSelected($0.commitText) }
    }

    // Spell mode: draws the word being spelled in the spelling strip and keys.
    func renderSpell(roman: String, snapshot: IosSpellSnapshot, notice: String?) {
        spellStripView.render(roman: roman, snapshot: snapshot, notice: notice)
        spellKeyAreaView.render(snapshot)
    }

    func render(_ state: IosRenderState, romanHint: String, keyboardState: KeyboardState, romanCursor: Int? = nil) {
        englishToolPill.isHidden = true
        if keyboardState == .charPick {
            stripDisplay.clear()
        } else {
            stripDisplay.render(state, romanBuffer: romanHint, cursor: romanCursor)
        }
        let presentation: CandidateRowPresentation = keyboardState == .charPick ? .charPick : .composition
        candidateRowDisplay.render(state, presentation: presentation)
    }

    // The idle Khmer chrome: row 1 (the strip) shows the tool pill, row 2 (the candidate row) the
    // next words (the starter words when none are predicted), empty while the row is not loaded or
    // next-word is off. A word tap goes to `onWordTapped`; a
    // long-press on a learned word goes to `onWordLongPress` with its chip's frame in this view's
    // space, so Forget anchors to row 2.
    func showIdleChrome(
        content: RowContent,
        appearance: KeyboardAppearance,
        activeTool: IdleTool?,
        onTool: @escaping (IdleTool) -> Void,
        onWordTapped: @escaping (String) -> Void,
        onWordLongPress: @escaping (IosNextWordItem, CGRect) -> Void
    ) {
        englishToolPill.isHidden = true
        stripDisplay.showIdleTools(appearance: appearance, active: activeTool, onTap: onTool)
        switch content {
        case .empty:
            candidateRowDisplay.clear()
        case .words(let items):
            candidateRowDisplay.showIdleWords(items, onTap: onWordTapped) { [weak self] item, chipFrame in
                guard let self else { return }
                onWordLongPress(item, self.candidateRowView.convert(chipFrame, to: self))
            }
        }
    }

    enum VoiceRow { case strip, candidateRow }

    // Puts the voice recorder where the tool pill is, or takes it away (nil).
    func showVoiceRecorder(over row: VoiceRow?) {
        voiceRecorderView.isHidden = row == nil
        guard let row else { return }
        (row == .strip ? voiceOverCandidateRow : voiceOverStrip).isActive = false
        (row == .strip ? voiceOverStrip : voiceOverCandidateRow).isActive = true
        stripDisplay.clear()
        englishToolPill.isHidden = true
    }

    // Suggest Character with no candidates: both rows stay empty at their usual height.
    func showCharPickEmpty() {
        englishToolPill.isHidden = true
        stripDisplay.clear()
        candidateRowDisplay.clear()
    }

    // English mode: word completions as plain text in the candidate row.
    func showEnglishSuggestions(_ words: [String], onSelected: @escaping (String) -> Void) {
        englishToolPill.isHidden = true
        stripDisplay.clear()
        candidateRowDisplay.showQuickAccess(words.map { QuickAccessItem($0) }) { onSelected($0.commitText) }
    }

    // English between words: the tool pill (globe first) fills the one English row, centred
    // over the candidate row, so the next-keyboard globe is there whenever no word is typed.
    func showEnglishIdle(appearance: KeyboardAppearance, onTool: @escaping (IdleTool) -> Void) {
        stripDisplay.clear()
        candidateRowDisplay.clear()
        englishToolPill.update(appearance: appearance, active: nil, onTap: onTool)
        englishToolPill.isHidden = false
    }

    /// While a word is typed the ✦ key rests and its area types A and Z (see SmartKeyTouchRule).
    func setSmartKey(composing: Bool, state: KeyboardState) {
        for layer in [qwertyView, numericView, symbolsView] {
            (layer as? KeyAreaView)?.setSmartKey(composing: composing, state: state)
        }
    }

    func clearStrip() {
        englishToolPill.isHidden = true
        stripDisplay.clear()
        candidateRowDisplay.clear()
    }

    // Draws what ForgetFlow shows: the card under `anchor` (root space), or the notice over the
    // candidate row (row 2), where both a learned word and a saved one sit.
    func showForget(_ ui: ForgetUi, anchor: CGRect) {
        switch ui {
        case .hidden:
            forgetCardView.hide()
        case .card:
            forgetCardView.showCard(under: anchor)
        case .notice(let target):
            forgetCardView.showNotice(word: target.word, over: candidateRowView)
        case .message(let text):
            forgetCardView.showMessage(text, over: candidateRowView)
        }
    }

    func showKeyPreview(label: String, from sourceKey: UIView) {
        keyPreviewPopup?.removeFromSuperview()
        let popup = KeyPreviewPopupView(label: label)
        keyPreviewSourceKey = sourceKey
        popup.frame = KeyPreviewPopupView.frame(sourceFrame: sourceKey.convert(sourceKey.bounds, to: self), in: bounds)
        addSubview(popup)
        keyPreviewPopup = popup
    }

    func hideKeyPreview() {
        keyPreviewPopup?.removeFromSuperview()
        keyPreviewPopup = nil
        keyPreviewSourceKey = nil
    }

    // The popup frame is computed at touch time, but the first keystroke of a
    // composition expands the chrome: the keyboard grows while the keys stay
    // bottom-anchored, so a static frame would ride up over the strip. Re-anchor
    // to the source key on every layout pass — this also makes the popup animate
    // along with the chrome expansion.
    override func layoutSubviews() {
        super.layoutSubviews()
        // The notice follows its row as the chrome resizes.
        forgetCardView.setNeedsLayout()
        guard let popup = keyPreviewPopup else { return }
        guard let key = keyPreviewSourceKey, key.superview != nil else {
            hideKeyPreview()
            return
        }
        popup.frame = KeyPreviewPopupView.frame(sourceFrame: key.convert(key.bounds, to: self), in: bounds)
    }
}

final class KeyPreviewPopupView: UIView {
    static let edgeInset: CGFloat = 4
    static let verticalGap: CGFloat = 6

    let previewLabel: String

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let labelView = UILabel()

    init(label: String) {
        self.previewLabel = label
        super.init(frame: .zero)

        isUserInteractionEnabled = false
        addSubview(blurView)
        addSubview(labelView)

        labelView.text = label
        labelView.textAlignment = .center
        labelView.font = .systemFont(ofSize: 28, weight: .medium)
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError("use init(label:)") }

    static func frame(sourceFrame: CGRect, in bounds: CGRect) -> CGRect {
        let width = max(sourceFrame.width * 1.55, 48)
        let height = max(sourceFrame.height * 1.35, 56)
        let unclampedX = sourceFrame.midX - width / 2
        let minX = bounds.minX + edgeInset
        let maxX = bounds.maxX - edgeInset - width
        let x = min(max(unclampedX, minX), maxX)
        let y = max(bounds.minY + edgeInset, sourceFrame.minY - height - verticalGap)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        blurView.frame = bounds
        labelView.frame = bounds
        let radius = GlassColorSpec.keyCornerRadius(height: bounds.height)
        blurView.layer.cornerRadius = radius
        blurView.clipsToBounds = true
        layer.cornerRadius = radius
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateAppearance()
    }

    private func updateAppearance() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        backgroundColor = GlassColorSpec.pressedBackground(isDark: isDark)
        labelView.textColor = .label
        layer.borderWidth = 1
        layer.borderColor = GlassColorSpec.borderColor(isDark: isDark).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = isDark ? 0.24 : 0.14
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)
    }
}
