import UIKit

final class StripView: UIView, KeyboardStripDisplaying {

    private static let romanFont = UIFont.systemFont(ofSize: 12)

    private let romanRow = UILabel()
    private let khmerRow = UIStackView()
    // ✎ at the right end while composing: opens spell mode on the guess.
    let spellButton = UIButton(type: .system)
    private let segmentPool = StripLabelPool()
    private var tappableSegmentLabels: [UILabel] = []
    private var quickAccessItems: [QuickAccessItem] = []
    private var onQuickAccessSelected: ((QuickAccessItem) -> Void)?

    // The next-word row: chips sized to their words in a row that scrolls sideways. Shown in
    // place of the Khmer row while the idle words are up.
    let idleWordScroll = UIScrollView()
    private let idleWordContent = UIView()
    private let idleWordRow = UIStackView()
    private var idleWordPool: [WordChipLabel] = []
    private var idleWords: [IosNextWordItem] = []
    private var onIdleWordTap: ((String) -> Void)?
    private var onIdleWordLongPress: ((IosNextWordItem, CGRect) -> Void)?

    var onKhmerRowTapped: (() -> Void)?
    var onKhmerRowLongPressed: (() -> Void)?
    var onSegmentFocused: ((Int) -> Void)?
    var onSpellTapped: (() -> Void)?

    // Width kept clear at both ends for ✎, so the word stays centred.
    static let spellButtonWidth: CGFloat = 44
    // Room either side of a next-word chip's word, and between chips (Android parity).
    static let wordChipPadding: CGFloat = 14
    static let wordChipGap: CGFloat = 6

    // Pure hit-test: which label (if any) contains `point`. A single tap
    // recognizer on the whole row delegates to this instead of racing two
    // recognizers (one on the row, one per label) for the same touch.
    static func segmentIndex(at point: CGPoint, labelFrames: [CGRect]) -> Int? {
        labelFrames.firstIndex { $0.contains(point) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    // MARK: - Public API

    func render(_ state: IosRenderState, romanBuffer: String, cursor: Int? = nil) {
        hideIdleWords()
        romanRow.isHidden = false
        quickAccessItems = []
        onQuickAccessSelected = nil
        segmentPool.setQuickAccessFeedbackEnabled(false, for: [])
        khmerRow.distribution = .equalSpacing
        romanRow.attributedText = StripPresentationSpec.romanRowAttributed(
            text: StripPresentationSpec.romanRowText(state: state, romanBuffer: romanBuffer),
            caretOffset: StripPresentationSpec.romanRowCaretOffset(state: state, romanBuffer: romanBuffer, cursor: cursor),
            caretColor: GlassColorSpec.romanCaretColor(),
            attributes: [.font: Self.romanFont, .foregroundColor: UIColor.secondaryLabel]
        )
        rebuildKhmerRow(state: state)
        spellButton.isHidden = romanBuffer.isEmpty && state.preedit.isEmpty
    }

    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void) {
        hideIdleWords()
        spellButton.isHidden = true
        romanRow.isHidden = true
        quickAccessItems = items
        onQuickAccessSelected = onSelected
        khmerRow.distribution = .fillEqually
        let visible = segmentPool.sync(count: items.count, in: khmerRow)
        for (index, label) in visible.enumerated() {
            let item = items[index]
            label.attributedText = nil
            label.text = item.displayText
            label.font = .systemFont(ofSize: 20, weight: .regular)
            label.textColor = .label
            label.textAlignment = .center
            label.accessibilityLabel = item.accessibilityLabel ?? item.displayText
        }
        tappableSegmentLabels = visible
        segmentPool.setQuickAccessFeedbackEnabled(true, for: visible)
    }

    // The next-word row: one chip per word, each as wide as its word, in a row that scrolls
    // sideways and starts at its first word. A tap sends the word; a long-press on a learned
    // word sends the item and the chip's frame in this strip's space. A long-press elsewhere on
    // the row keeps the CharPick toggle.
    func showIdleWords(
        _ items: [IosNextWordItem],
        onTap: @escaping (String) -> Void,
        onLongPress: @escaping (IosNextWordItem, CGRect) -> Void
    ) {
        spellButton.isHidden = true
        romanRow.isHidden = true
        khmerRow.isHidden = true
        quickAccessItems = []
        onQuickAccessSelected = nil
        segmentPool.setQuickAccessFeedbackEnabled(false, for: [])
        segmentPool.sync(count: 0, in: khmerRow)
        tappableSegmentLabels = []

        idleWords = items
        onIdleWordTap = onTap
        onIdleWordLongPress = onLongPress
        while idleWordPool.count < items.count {
            let chip = WordChipLabel()
            idleWordRow.addArrangedSubview(chip)
            idleWordPool.append(chip)
        }
        for (index, chip) in idleWordPool.enumerated() {
            guard index < items.count else {
                chip.isHidden = true
                continue
            }
            chip.isHidden = false
            chip.text = items[index].text
            chip.accessibilityLabel = items[index].text
        }
        idleWordScroll.isHidden = false
        idleWordScroll.contentOffset = .zero
    }

    // The visible next-word chips, in row order.
    var idleWordChips: [UILabel] {
        Array(idleWordPool.prefix(idleWords.count))
    }

    func clear() {
        hideIdleWords()
        spellButton.isHidden = true
        romanRow.isHidden = false
        quickAccessItems = []
        onQuickAccessSelected = nil
        segmentPool.setQuickAccessFeedbackEnabled(false, for: [])
        romanRow.attributedText = nil
        romanRow.text = ""
        segmentPool.sync(count: 0, in: khmerRow)
    }

    // MARK: - Setup

    private func setup() {
        backgroundColor = .clear

        romanRow.font = Self.romanFont
        romanRow.textColor = .secondaryLabel
        romanRow.textAlignment = .center
        romanRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(romanRow)

        khmerRow.axis = .horizontal
        khmerRow.spacing = 8
        khmerRow.alignment = .center
        khmerRow.distribution = .equalSpacing
        khmerRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(khmerRow)

        spellButton.setTitle("✎", for: .normal)
        spellButton.titleLabel?.font = .systemFont(ofSize: 22)
        spellButton.tintColor = .label
        spellButton.accessibilityLabel = SpellCopy.openSpelling
        spellButton.isHidden = true
        spellButton.translatesAutoresizingMaskIntoConstraints = false
        spellButton.addTarget(self, action: #selector(spellTapped), for: .touchUpInside)
        addSubview(spellButton)

        let separator = UIView()
        separator.backgroundColor = UIColor.separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)

        NSLayoutConstraint.activate([
            // Flush to the strip's top edge; content is top-anchored so the strip's
            // spare height is clear space at the BOTTOM (below the Khmer).
            romanRow.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            romanRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            romanRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            romanRow.heightAnchor.constraint(equalToConstant: 14),

            // A proper gap under the roman row. The Khmer row sizes to its own content
            // and is NOT stretched to the separator, so the strip's spare height falls
            // BELOW it (clearance for the below-base marks ្ញុ) instead of floating it.
            khmerRow.topAnchor.constraint(equalTo: romanRow.bottomAnchor, constant: 4),
            khmerRow.centerXAnchor.constraint(equalTo: centerXAnchor),
            khmerRow.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Self.spellButtonWidth),
            khmerRow.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.spellButtonWidth),

            spellButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            spellButton.topAnchor.constraint(equalTo: topAnchor),
            spellButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            spellButton.widthAnchor.constraint(equalToConstant: Self.spellButtonWidth),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        setupIdleWordRow()
        addKhmerRowTapGesture()
    }

    private func setupIdleWordRow() {
        idleWordScroll.showsHorizontalScrollIndicator = false
        idleWordScroll.showsVerticalScrollIndicator = false
        idleWordScroll.bounces = false
        idleWordScroll.alwaysBounceVertical = false
        idleWordScroll.isHidden = true
        idleWordScroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(idleWordScroll)

        idleWordContent.translatesAutoresizingMaskIntoConstraints = false
        idleWordScroll.addSubview(idleWordContent)

        idleWordRow.axis = .horizontal
        idleWordRow.spacing = Self.wordChipGap
        idleWordRow.alignment = .fill
        idleWordRow.distribution = .fill
        idleWordRow.translatesAutoresizingMaskIntoConstraints = false
        idleWordContent.addSubview(idleWordRow)

        // The content is as wide as the chips, and at least as wide as the strip, so a short
        // row sits centred and a long one scrolls.
        let content = idleWordScroll.contentLayoutGuide
        let frame = idleWordScroll.frameLayoutGuide
        let fitWidth = idleWordContent.widthAnchor.constraint(equalToConstant: 0)
        fitWidth.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            idleWordScroll.topAnchor.constraint(equalTo: topAnchor),
            idleWordScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            idleWordScroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            idleWordScroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -0.5),

            idleWordContent.topAnchor.constraint(equalTo: content.topAnchor),
            idleWordContent.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            idleWordContent.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            idleWordContent.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            idleWordContent.heightAnchor.constraint(equalTo: frame.heightAnchor),
            idleWordContent.widthAnchor.constraint(greaterThanOrEqualTo: frame.widthAnchor),
            fitWidth,

            idleWordRow.topAnchor.constraint(equalTo: idleWordContent.topAnchor),
            idleWordRow.bottomAnchor.constraint(equalTo: idleWordContent.bottomAnchor),
            idleWordRow.centerXAnchor.constraint(equalTo: idleWordContent.centerXAnchor),
            idleWordRow.leadingAnchor.constraint(greaterThanOrEqualTo: idleWordContent.leadingAnchor, constant: 4),
            idleWordRow.trailingAnchor.constraint(lessThanOrEqualTo: idleWordContent.trailingAnchor, constant: -4),
        ])

        // A drag scrolls the row: the tap and the long-press both fail once the finger moves.
        let tap = UITapGestureRecognizer(target: self, action: #selector(idleWordTapGesture(_:)))
        idleWordScroll.addGestureRecognizer(tap)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(idleWordLongPressGesture(_:)))
        longPress.minimumPressDuration = 0.4
        idleWordScroll.addGestureRecognizer(longPress)
    }

    // Every composing render passes here, so a row that is already hidden costs nothing.
    private func hideIdleWords() {
        guard !idleWordScroll.isHidden else { return }
        idleWordScroll.isHidden = true
        khmerRow.isHidden = false
        idleWords = []
        onIdleWordTap = nil
        onIdleWordLongPress = nil
        idleWordPool.forEach { $0.isHidden = true }
    }

    // MARK: - Next-word row taps

    // The chip under `point` (in this strip's space), if any.
    private func idleWordIndex(at point: CGPoint) -> Int? {
        let frames = idleWordChips.map { $0.convert($0.bounds, to: self) }
        return Self.segmentIndex(at: point, labelFrames: frames)
    }

    func idleWordTapped(at point: CGPoint) {
        guard let index = idleWordIndex(at: point) else { return }
        onIdleWordTap?(idleWords[index].text)
    }

    func idleWordLongPressed(at point: CGPoint) {
        if let index = idleWordIndex(at: point), idleWords[index].learned {
            let chip = idleWordChips[index]
            onIdleWordLongPress?(idleWords[index], chip.convert(chip.bounds, to: self))
        } else {
            onKhmerRowLongPressed?()
        }
    }

    @objc private func idleWordTapGesture(_ gr: UITapGestureRecognizer) {
        idleWordTapped(at: gr.location(in: self))
    }

    @objc private func idleWordLongPressGesture(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        idleWordLongPressed(at: gr.location(in: self))
    }

    // MARK: - Khmer row chips

    private func rebuildKhmerRow(state: IosRenderState) {
        let texts = StripPresentationSpec.segmentKhmerTexts(state: state)
        let focusedIdx = StripPresentationSpec.focusedSegmentIndex(state: state)
        let selectedIndex = Int(state.selectedPhraseIndex)
        let selectedPhrase = state.phraseCandidates.indices.contains(selectedIndex)
            ? state.phraseCandidates[selectedIndex]
            : nil
        let needsUnverifiedMarker = selectedPhrase?.fromModel == true && selectedPhrase?.lexiconVerified == false
        // A saved personal word shows ★ before the reading (the Phrase Wheel leaves it out).
        let showsPersonal = StripPresentationSpec.stripShowsPersonal(state: state)

        if texts.isEmpty {
            let candidate = state.candidates.isEmpty ? "" :
                state.candidates[state.selectedIndex.map { Int($0) } ?? 0]
            guard !candidate.isEmpty else {
                segmentPool.sync(count: 0, in: khmerRow)
                tappableSegmentLabels = []
                return
            }
            let visible = segmentPool.sync(count: 1, in: khmerRow)
            let lbl = visible[0]
            lbl.attributedText = nil
            lbl.text = candidate
            lbl.font = .systemFont(ofSize: 18, weight: .medium)
            lbl.textColor = .label
            if showsPersonal {
                lbl.attributedText = Self.starred(candidate, attributes: [
                    .font: UIFont.systemFont(ofSize: 18, weight: .medium), .foregroundColor: UIColor.label,
                ])
            }
            tappableSegmentLabels = visible
        } else {
            let visible = segmentPool.sync(count: texts.count, in: khmerRow)
            for (idx, lbl) in visible.enumerated() {
                let text = texts[idx]
                let focused = idx == focusedIdx
                let showsMarker = needsUnverifiedMarker && idx == 0
                let showsStar = showsPersonal && idx == 0
                if showsStar {
                    var attributes: [NSAttributedString.Key: Any] = [
                        .font: focused ? UIFont.systemFont(ofSize: 18, weight: .bold) : UIFont.systemFont(ofSize: 18),
                        .foregroundColor: focused ? UIColor.label : UIColor.secondaryLabel,
                    ]
                    if focused { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                    lbl.attributedText = Self.starred(text, attributes: attributes)
                } else if focused || showsMarker {
                    var attributes: [NSAttributedString.Key: Any] = [
                        .font: focused
                            ? UIFont.systemFont(ofSize: 18, weight: .bold)
                            : UIFont.systemFont(ofSize: 18),
                        .foregroundColor: focused ? UIColor.label : UIColor.secondaryLabel,
                    ]
                    if focused {
                        attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    let markedText = NSMutableAttributedString(
                        string: showsMarker ? "✦ " + text : text,
                        attributes: attributes
                    )
                    if showsMarker {
                        markedText.addAttribute(.foregroundColor, value: UIColor.systemRed,
                            range: NSRange(location: 0, length: 1))
                    }
                    lbl.attributedText = markedText
                } else {
                    lbl.attributedText = nil
                    lbl.text = text
                    lbl.font = .systemFont(ofSize: 18)
                    lbl.textColor = .secondaryLabel
                }
            }
            tappableSegmentLabels = visible
        }
    }

    // "★ " + text, the star in the accent colour and never underlined.
    static func starred(_ text: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let result = NSMutableAttributedString(string: CandidateMarker.marked(text, .personal), attributes: attributes)
        let star = NSRange(location: 0, length: (CandidateMarker.personal.glyph as NSString).length)
        result.addAttribute(.foregroundColor, value: CandidateMarker.personalColor, range: star)
        result.removeAttribute(.underlineStyle, range: star)
        return result
    }

    // MARK: - Tap / long-press on khmer row

    private func addKhmerRowTapGesture() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(khmerRowTapped(_:)))
        khmerRow.addGestureRecognizer(tap)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(khmerRowLongPressed))
        longPress.minimumPressDuration = 0.4
        khmerRow.addGestureRecognizer(longPress)
    }

    // A single recognizer on the whole row decides, per tap, whether it landed
    // on a chip (→ focus that segment) or empty row space (→ commit). Avoids
    // running two recognizers (row + per-label) that would otherwise both
    // fire for the same touch.
    @objc private func khmerRowTapped(_ gr: UITapGestureRecognizer) {
        let point = gr.location(in: khmerRow)
        let frames = tappableSegmentLabels.map { $0.frame }
        if let index = StripView.segmentIndex(at: point, labelFrames: frames) {
            if quickAccessItems.indices.contains(index) {
                onQuickAccessSelected?(quickAccessItems[index])
            } else {
                onSegmentFocused?(index)
            }
        } else if quickAccessItems.isEmpty {
            onKhmerRowTapped?()
        } else {
            return
        }
    }

    @objc private func spellTapped() {
        onSpellTapped?()
    }

    @objc private func khmerRowLongPressed(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        onKhmerRowLongPressed?()
    }
}

// A next-word chip: the word alone, as wide as the word plus padding, never truncated. A touch
// on it clicks and dims it briefly; the scroll view holds touches back while a drag may start,
// so a drag gives no feedback.
private final class WordChipLabel: UILabel {
    private static let haptic = UIImpactFeedbackGenerator(style: .light)
    private static let minimumWidth: CGFloat = 48

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .systemFont(ofSize: 20, weight: .regular)
        textColor = .label
        textAlignment = .center
        numberOfLines = 1
        lineBreakMode = .byClipping
        isUserInteractionEnabled = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: max(size.width + 2 * StripView.wordChipPadding, Self.minimumWidth), height: size.height)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        UIDevice.current.playInputClick()
        Self.haptic.impactOccurred(intensity: 0.5)
        Self.haptic.prepare()
        UIView.animate(withDuration: 0.08) { self.alpha = 0.65 }
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        restore()
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        restore()
        super.touchesCancelled(touches, with: event)
    }

    private func restore() {
        UIView.animate(withDuration: 0.22) { self.alpha = 1 }
    }
}
