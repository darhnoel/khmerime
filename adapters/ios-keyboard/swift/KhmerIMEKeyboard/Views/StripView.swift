import UIKit

final class StripView: UIView, KeyboardStripDisplaying {

    private static let romanFont = UIFont.systemFont(ofSize: 12)

    private let romanRow = UILabel()
    private let khmerRow = UIStackView()
    // ✎ at the right end while composing: opens spell mode on the guess.
    let spellButton = UIButton(type: .system)
    private let segmentPool = StripLabelPool()
    private var tappableSegmentLabels: [UILabel] = []

    // The idle tools: one pill of three icon segments, shown in place of the Khmer row while the
    // keyboard is idle. Built once; a later showIdleTools updates it in place.
    let idleToolPill = IdleToolPillView()

    var onKhmerRowTapped: (() -> Void)?
    var onKhmerRowLongPressed: (() -> Void)?
    var onSegmentFocused: ((Int) -> Void)?
    var onSpellTapped: (() -> Void)?

    // Width kept clear at both ends for ✎, so the word stays centred.
    static let spellButtonWidth: CGFloat = 44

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
        hideIdleTools()
        romanRow.isHidden = false
        romanRow.attributedText = StripPresentationSpec.romanRowAttributed(
            text: StripPresentationSpec.romanRowText(state: state, romanBuffer: romanBuffer),
            caretOffset: StripPresentationSpec.romanRowCaretOffset(state: state, romanBuffer: romanBuffer, cursor: cursor),
            caretColor: GlassColorSpec.romanCaretColor(),
            attributes: [.font: Self.romanFont, .foregroundColor: UIColor.secondaryLabel]
        )
        rebuildKhmerRow(state: state)
        spellButton.isHidden = romanBuffer.isEmpty && state.preedit.isEmpty
    }

    // The idle tools: one centred pill of three icon segments (◐ ⚙ ✎). While the pill is already
    // up this updates the appearance icon, the active segment and the callback in place and keeps
    // the buttons, so a touch that is mid-press survives a next-word update.
    func showIdleTools(appearance: KeyboardAppearance, active: IdleTool?, onTap: @escaping (IdleTool) -> Void) {
        spellButton.isHidden = true
        romanRow.isHidden = true
        khmerRow.isHidden = true
        segmentPool.sync(count: 0, in: khmerRow)
        tappableSegmentLabels = []
        idleToolPill.update(appearance: appearance, active: active, onTap: onTap)
        idleToolPill.isHidden = false
    }

    var idleToolButtons: [UIButton] { idleToolPill.buttons }
    var idleToolDividers: [UIView] { idleToolPill.dividers }
    var idleToolSymbolNames: [String] { idleToolPill.symbolNames }

    func clear() {
        hideIdleTools()
        spellButton.isHidden = true
        romanRow.isHidden = false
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

        idleToolPill.isHidden = true
        idleToolPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(idleToolPill)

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

            // Centred in the strip above its bottom hairline.
            idleToolPill.centerXAnchor.constraint(equalTo: centerXAnchor),
            idleToolPill.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -0.25),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        addKhmerRowTapGesture()
    }

    // Every composing render passes here, so a pill that is already hidden costs nothing.
    private func hideIdleTools() {
        guard !idleToolPill.isHidden else { return }
        idleToolPill.isHidden = true
        khmerRow.isHidden = false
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
            onSegmentFocused?(index)
        } else {
            onKhmerRowTapped?()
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

// The idle tool pill (row 1 of the idle Khmer keyboard; the English row between words): the key
// glass and border, a radius of half its height, and its icon segments split by thin dividers. Each segment is its own touch target.
final class IdleToolPillView: UIView {

    static let height: CGFloat = 44
    static let segmentWidth: CGFloat = 52
    private static let dividerHeight: CGFloat = 20

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let stack = UIStackView()
    private(set) var buttons: [IdleToolButton] = []
    private(set) var dividers: [UIView] = []
    private var onTap: ((IdleTool) -> Void)?

    var symbolNames: [String] { buttons.map(\.symbolName) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.borderWidth = 1
        clipsToBounds = true
        blurView.isUserInteractionEnabled = false
        blurView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blurView)

        stack.axis = .horizontal
        stack.alignment = .center
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        for (index, tool) in IdleToolSpec.tools(voice: VoiceSupport.installed != nil).enumerated() {
            if index > 0 {
                let divider = UIView()
                divider.translatesAutoresizingMaskIntoConstraints = false
                divider.widthAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
                divider.heightAnchor.constraint(equalToConstant: Self.dividerHeight).isActive = true
                dividers.append(divider)
                stack.addArrangedSubview(divider)
            }
            let button = IdleToolButton(tool: tool)
            // The controller wires every globe-tagged button to UIKit's next-keyboard handling.
            if tool == .globe { button.tag = globeKeyViewTag }
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: Self.segmentWidth),
                button.heightAnchor.constraint(equalToConstant: Self.height),
            ])
            button.addAction(UIAction { [weak self] _ in self?.onTap?(tool) }, for: .touchUpInside)
            buttons.append(button)
            stack.addArrangedSubview(button)
        }

        NSLayoutConstraint.activate([
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    // Swaps the appearance icon, the active segment and the callback. The buttons stay.
    func update(appearance: KeyboardAppearance, active: IdleTool?, onTap: @escaping (IdleTool) -> Void) {
        self.onTap = onTap
        for button in buttons {
            button.setSymbol(IdleToolSpec.symbolName(button.tool, appearance: appearance))
            button.isSelected = button.tool == active
        }
        updateColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        updateColors()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateColors()
    }

    private func updateColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        layer.borderColor = GlassColorSpec.borderColor(isDark: isDark).cgColor
        let divider = GlassColorSpec.borderColor(isDark: isDark)
        dividers.forEach { $0.backgroundColor = divider }
        buttons.forEach { $0.backgroundColor = $0.isSelected ? GlassColorSpec.selectedCandidateBackground(isDark: isDark) : .clear }
    }
}

// One segment of the pill: an SF Symbol. A touch on it gives the next-word chip's press feedback.
final class IdleToolButton: UIButton {
    private static let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)

    let tool: IdleTool
    private(set) var symbolName = ""

    init(tool: IdleTool) {
        self.tool = tool
        super.init(frame: .zero)
        tintColor = .label
        // The press dim comes from ChipPressFeedback alone, as on a word chip; UIKit's own image
        // highlight would darken the symbol a second time.
        adjustsImageWhenHighlighted = false
        accessibilityLabel = IdleToolSpec.accessibilityLabel(tool)
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("use init(tool:)") }

    func setSymbol(_ name: String) {
        guard name != symbolName else { return }
        symbolName = name
        setImage(UIImage(systemName: name, withConfiguration: Self.symbolConfiguration), for: .normal)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        ChipPressFeedback.began(self)
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        ChipPressFeedback.ended(self)
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        ChipPressFeedback.ended(self)
        super.touchesCancelled(touches, with: event)
    }
}
