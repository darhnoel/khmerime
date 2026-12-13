import UIKit
import CoreText

// SpellStripView
// ==============
// The preedit strip while spelling a personal word: ✕ on the left, the roman on top, the Khmer
// spelling with its cursor below, រក្សាទុក (Save) on the right. Tapping or dragging along the
// Khmer moves the cursor; tapping inside a syllable selects it (blue box) so one of its parts can
// be replaced. When Save could not store the word, the top line shows the Full Access request
// instead of the roman. Everything draws inside the keyboard's own area. Mirrors the Android
// SpellStripView.

final class SpellStripView: UIView {

    var onCancel: (() -> Void)?
    var onSave: (() -> Void)?
    var onSetCursor: ((Int) -> Void)?
    var onSelectSyllable: ((Int) -> Void)?

    static let selectionBlue = UIColor(red: 0x4A / 255, green: 0x90 / 255, blue: 0xE2 / 255, alpha: 1)

    private let closeButton = UIButton(type: .system)
    private let saveButton = UIButton(configuration: .filled())
    private let topLine = UILabel()
    let wordView = SpellWordView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    func render(roman: String, snapshot: IosSpellSnapshot, notice: String?) {
        if let notice {
            topLine.text = notice
            topLine.textColor = CandidateMarker.personalColor
        } else {
            topLine.text = roman
            topLine.textColor = .secondaryLabel
        }
        saveButton.isEnabled = snapshot.canSave
        wordView.render(snapshot)
    }

    // MARK: - Setup

    private func setup() {
        backgroundColor = .clear

        let xmark = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        closeButton.setImage(xmark, for: .normal)
        closeButton.tintColor = .label
        closeButton.accessibilityLabel = SpellCopy.cancel
        closeButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        saveButton.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)
        applySaveColors()

        topLine.font = .systemFont(ofSize: 12)
        topLine.textAlignment = .center
        topLine.adjustsFontSizeToFitWidth = true
        topLine.minimumScaleFactor = 0.75

        wordView.onSetCursor = { [weak self] in self?.onSetCursor?($0) }
        wordView.onSelectSyllable = { [weak self] in self?.onSelectSyllable?($0) }

        let separator = UIView()
        separator.backgroundColor = .separator

        // The pill keeps its own width; the word takes what is left.
        saveButton.setContentHuggingPriority(.required, for: .horizontal)
        saveButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        wordView.setContentHuggingPriority(.defaultLow, for: .horizontal)

        for view in [closeButton, saveButton, topLine, wordView, separator] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            closeButton.topAnchor.constraint(equalTo: topAnchor),
            closeButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 44),

            saveButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            saveButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            saveButton.heightAnchor.constraint(equalToConstant: 34),

            topLine.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            topLine.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 4),
            topLine.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -4),
            topLine.heightAnchor.constraint(equalToConstant: 15),

            wordView.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            wordView.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor),
            wordView.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -4),
            wordView.bottomAnchor.constraint(equalTo: separator.topAnchor),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
        ])
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applySaveColors()
    }

    // Light pill on dark, dark pill on light.
    private func applySaveColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        config.baseBackgroundColor = isDark ? .white : UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
        config.baseForegroundColor = isDark ? .black : .white
        config.attributedTitle = AttributedString(
            SpellCopy.save,
            attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .semibold)])
        )
        saveButton.configuration = config
        // The fade, not the system's disabled grey, shows there is nothing to save.
        saveButton.configurationUpdateHandler = { button in
            button.alpha = button.isEnabled ? 1 : 0.35
        }
    }

    @objc private func cancelTapped() { onCancel?() }
    @objc private func saveTapped() { onSave?() }
}

// SpellWordView
// =============
// The Khmer line of the spelling strip: the word, centred, with a blue cursor or a blue box
// around the selected syllable. Positions come from the shaped line (CTLine), so a mark inside a
// cluster lands within the cluster. Snapshot indices count Unicode scalars; Khmer is all BMP, so
// they equal UTF-16 offsets.
final class SpellWordView: UIView {

    var onSetCursor: ((Int) -> Void)?
    var onSelectSyllable: ((Int) -> Void)?

    private var snapshot: IosSpellSnapshot?
    private var line: CTLine?
    private var textLength = 0
    private var dragging = false
    private let font = UIFont.systemFont(ofSize: 24)
    private static let edgeSlop: CGFloat = 6

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    func render(_ snapshot: IosSpellSnapshot) {
        self.snapshot = snapshot
        let attributed = NSAttributedString(string: snapshot.text, attributes: [
            .font: font, .foregroundColor: UIColor.label,
        ])
        line = CTLineCreateWithAttributedString(attributed)
        textLength = (snapshot.text as NSString).length
        rebuildSyllableElements()
        setNeedsDisplay()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if let snapshot { render(snapshot) }
    }

    // MARK: - Geometry

    private var lineWidth: CGFloat {
        guard let line else { return 0 }
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private var textLeft: CGFloat { (bounds.width - lineWidth) / 2 }

    // x of the boundary before char `offset`, in view coordinates.
    private func x(at offset: Int) -> CGFloat {
        guard let line else { return textLeft }
        let clamped = min(max(offset, 0), textLength)
        return textLeft + CTLineGetOffsetForStringIndex(line, clamped, nil)
    }

    private func nearestOffset(to x: CGFloat) -> Int {
        var best = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for offset in 0...max(textLength, 0) {
            let distance = abs(self.x(at: offset) - x)
            if distance < bestDistance {
                best = offset
                bestDistance = distance
            }
        }
        return best
    }

    // MARK: - Drawing

    override func draw(_ rect: CGRect) {
        guard let line, let snapshot, let context = UIGraphicsGetCurrentContext() else { return }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let top = (bounds.height - ascent - descent) / 2
        let baseline = top + ascent

        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.textPosition = CGPoint(x: textLeft, y: bounds.height - baseline)
        CTLineDraw(line, context)
        context.restoreGState()

        // The Khmer fallback font is taller than the line box; keep the marks inside the view.
        let markTop = max(top, 1)
        let markBottom = min(top + ascent + descent, bounds.height - 1)

        SpellStripView.selectionBlue.setStroke()
        let selected = snapshot.selectedSyllable.map { Int($0) }
        if let selected, snapshot.syllables.indices.contains(selected) {
            let syllable = snapshot.syllables[selected]
            let box = CGRect(
                x: x(at: Int(syllable.start)) - 3,
                y: markTop,
                width: x(at: Int(syllable.end)) - x(at: Int(syllable.start)) + 6,
                height: markBottom - markTop
            )
            let path = UIBezierPath(roundedRect: box, cornerRadius: 5)
            path.lineWidth = 1.5
            path.stroke()
        } else {
            let cursorX = x(at: Int(snapshot.cursor))
            let path = UIBezierPath()
            path.move(to: CGPoint(x: cursorX, y: markTop + 2))
            path.addLine(to: CGPoint(x: cursorX, y: markBottom - 2))
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.stroke()
        }
    }

    // MARK: - Accessibility

    // One element per syllable, so VoiceOver reads the word syllable by syllable and activating
    // one selects it, like a tap. Built on render; frames follow layout.
    private var syllableElements: [SyllableElement] = []

    override var accessibilityElements: [Any]? {
        get {
            updateSyllableFrames()
            return syllableElements
        }
        set {}
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateSyllableFrames()
    }

    private func rebuildSyllableElements() {
        guard let snapshot else { syllableElements = []; return }
        syllableElements = snapshot.syllables.enumerated().map { index, syllable in
            let element = SyllableElement(accessibilityContainer: self)
            element.accessibilityLabel = syllable.text
            element.accessibilityTraits = snapshot.selectedSyllable.map { Int($0) } == index
                ? [.button, .selected] : .button
            element.onActivate = { [weak self] in self?.onSelectSyllable?(index) }
            return element
        }
        updateSyllableFrames()
    }

    private func updateSyllableFrames() {
        guard let snapshot, snapshot.syllables.count == syllableElements.count else { return }
        for (element, syllable) in zip(syllableElements, snapshot.syllables) {
            let start = x(at: Int(syllable.start))
            element.accessibilityFrameInContainerSpace = CGRect(
                x: start, y: 0, width: x(at: Int(syllable.end)) - start, height: bounds.height
            )
        }
    }

    private final class SyllableElement: UIAccessibilityElement {
        var onActivate: (() -> Void)?
        override func accessibilityActivate() -> Bool {
            onActivate?()
            return true
        }
    }

    // MARK: - Touch

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .began || gesture.state == .changed else { return }
        moveCursor(to: gesture.location(in: self).x)
    }

    // A tap inside a syllable selects it; a tap near a syllable edge, beside the word, or on the
    // already selected syllable moves the cursor there.
    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard let snapshot else { return }
        let tapX = gesture.location(in: self).x
        let hit = snapshot.syllables.firstIndex { tapX >= x(at: Int($0.start)) && tapX < x(at: Int($0.end)) }
        let nearEdge: Bool = hit.map { index in
            let start = x(at: Int(snapshot.syllables[index].start))
            let end = x(at: Int(snapshot.syllables[index].end))
            let edge = min(Self.edgeSlop, (end - start) / 4)
            return tapX - start < edge || end - tapX < edge
        } ?? true
        if let hit, !nearEdge, hit != snapshot.selectedSyllable.map({ Int($0) }) {
            onSelectSyllable?(hit)
        } else {
            moveCursor(to: tapX)
        }
    }

    private func moveCursor(to x: CGFloat) {
        guard let snapshot else { return }
        let index = nearestOffset(to: x)
        if index != Int(snapshot.cursor) || snapshot.selectedSyllable != nil { onSetCursor?(index) }
    }
}
