import UIKit

protocol KeyboardCandidateRowDisplaying: AnyObject {
    func render(_ state: IosRenderState, presentation: CandidateRowPresentation)
    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void)
    // The idle Khmer row: the next words, as chips sized to their words in a row that scrolls
    // sideways. `onLongPress` gets a learned item and its chip's frame in this row's space.
    func showIdleWords(
        _ items: [IosNextWordItem],
        onTap: @escaping (String) -> Void,
        onLongPress: @escaping (IosNextWordItem, CGRect) -> Void
    )
    // The idle Khmer row when there are no words: the ten digits, sharing the row's width.
    func showIdleDigits(onSelected: @escaping (QuickAccessItem) -> Void)
    func clear()
    // A long-press on a ★ chip: the saved word (the roman it was matched on and the Khmer) and the
    // chip's frame in the row's space.
    var onSavedWordLongPress: ((PersonalWord, CGRect) -> Void)? { get set }
}

extension KeyboardCandidateRowDisplaying {
    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void) {}
    func showIdleWords(
        _ items: [IosNextWordItem],
        onTap: @escaping (String) -> Void,
        onLongPress: @escaping (IosNextWordItem, CGRect) -> Void
    ) {}
    func showIdleDigits(onSelected: @escaping (QuickAccessItem) -> Void) {}
}

enum CandidateRowPresentation {
    case composition
    case charPick
}

final class CandidateRowView: UIView, KeyboardCandidateRowDisplaying {

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let pool = StripLabelPool()
    private var tappableLabels: [UILabel] = []
    // Lets the long-press begin only on a ★ chip (the recognizer holds its delegate weakly).
    private lazy var savedWordGate = LongPressGate { [weak self] recognizer in
        guard let self else { return false }
        return self.savedWordLongPressBegins(at: recognizer.location(in: self.stack), in: self.stack)
    }
    // Parallel to the chips: the saved word behind a ★ chip, else nil.
    private var savedWords: [PersonalWord?] = []
    private var quickAccessItems: [QuickAccessItem] = []
    private var onQuickAccessSelected: ((QuickAccessItem) -> Void)?

    // Normal horizontal padding at the row edges when chips overflow and scroll.
    private static let edgeInset: CGFloat = 8
    // Room either side of a next-word chip's word, and between chips (Android parity).
    static let wordChipPadding: CGFloat = 14
    static let wordChipGap: CGFloat = 6

    // The next-word row: chips sized to their words in a row that scrolls sideways. Shown in
    // place of the candidate chips while the idle words are up.
    let idleWordScroll = UIScrollView()
    private let idleWordContent = UIView()
    private let idleWordRow = UIStackView()
    private var idleWordPool: [WordChipLabel] = []
    private var idleWords: [IosNextWordItem] = []
    private var onIdleWordTap: ((String) -> Void)?
    private var onIdleWordLongPress: ((IosNextWordItem, CGRect) -> Void)?

    // The idle digits: ten equal shares of the row's width, so they fit at any phone width and
    // never scroll.
    let idleDigitRow = UIStackView()
    private let digitPool = StripLabelPool()
    private var onDigitSelected: ((QuickAccessItem) -> Void)?

    var onCandidateSelected: ((Int) -> Void)?
    var onSavedWordLongPress: ((PersonalWord, CGRect) -> Void)?
    // A long-press on the idle row away from a learned word (the Suggest Character toggle).
    var onIdleRowLongPressed: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    // MARK: - Public API

    func render(_ state: IosRenderState, presentation: CandidateRowPresentation = .composition) {
        showChipRow()
        quickAccessItems = []
        onQuickAccessSelected = nil
        pool.setQuickAccessFeedbackEnabled(false, for: [])
        let selectedIndex: Int?
        switch presentation {
        case .composition:
            selectedIndex = state.selectedIndex.map { Int($0) } ?? (state.candidates.isEmpty ? nil : 0)
        case .charPick:
            selectedIndex = nil
        }
        // ★ only in the word candidates of a composition (Segment Edit Mode), never in CharPick.
        let personal = state.candidates.indices.map {
            presentation == .composition && StripPresentationSpec.isPersonalCandidate(state: state, index: $0)
        }
        rebuild(candidates: state.candidates, personal: personal, selectedIndex: selectedIndex, presentation: presentation)
        let roman = StripPresentationSpec.candidateRoman(state: state)
        savedWords = state.candidates.indices.map { personal[$0] ? PersonalWord(roman: roman, khmer: state.candidates[$0]) : nil }
    }

    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void) {
        showChipRow()
        quickAccessItems = items
        onQuickAccessSelected = onSelected
        let visible = pool.sync(count: items.count, in: stack)
        for (index, label) in visible.enumerated() {
            let item = items[index]
            label.text = item.displayText
            label.font = .systemFont(ofSize: 18, weight: .regular)
            label.textColor = .label
            label.accessibilityLabel = item.accessibilityLabel ?? item.displayText
        }
        tappableLabels = visible
        savedWords = []
        pool.setQuickAccessFeedbackEnabled(true, for: visible)
        setNeedsLayout()
    }


    // The next-word row: one chip per word, each as wide as its word, in a row that scrolls
    // sideways and starts at its first word. A tap sends the word; a long-press on a learned word
    // sends the item and the chip's frame in this row's space. A long-press elsewhere on the row
    // keeps the CharPick toggle.
    func showIdleWords(
        _ items: [IosNextWordItem],
        onTap: @escaping (String) -> Void,
        onLongPress: @escaping (IosNextWordItem, CGRect) -> Void
    ) {
        hideChipRow()
        hideIdleDigits()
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

    // The ten digits, side by side across the whole row.
    func showIdleDigits(onSelected: @escaping (QuickAccessItem) -> Void) {
        hideChipRow()
        hideIdleWords()
        onDigitSelected = onSelected
        let visible = digitPool.sync(count: QuickAccessSpec.digits.count, in: idleDigitRow)
        for (index, label) in visible.enumerated() {
            let item = QuickAccessSpec.digits[index]
            label.attributedText = nil
            label.text = item.displayText
            label.font = .systemFont(ofSize: 20, weight: .regular)
            label.textColor = .label
            label.textAlignment = .center
            label.accessibilityLabel = item.accessibilityLabel ?? item.displayText
        }
        digitPool.setQuickAccessFeedbackEnabled(true, for: visible)
        idleDigitRow.isHidden = false
    }

    var idleDigitLabels: [UILabel] {
        idleDigitRow.isHidden ? [] : digitPool.labels.filter { !$0.isHidden }
    }

    func clear() {
        showChipRow()
        quickAccessItems = []
        onQuickAccessSelected = nil
        pool.setQuickAccessFeedbackEnabled(false, for: [])
        rebuild(candidates: [], personal: [], selectedIndex: nil, presentation: .composition)
        savedWords = []
    }

    // MARK: - Setup

    private func setup() {
        backgroundColor = .clear

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.spacing = 13
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            // Stack pinned flush to the content guide; horizontal padding (edge
            // inset when scrolling, or centering slack when sparse) is applied via
            // scrollView.contentInset in layoutSubviews.
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(rowTapped(_:)))
        stack.addGestureRecognizer(tap)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(rowLongPressed(_:)))
        longPress.minimumPressDuration = 0.4
        longPress.delegate = savedWordGate
        stack.addGestureRecognizer(longPress)

        setupIdleWordRow()
        setupIdleDigitRow()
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

        // The content is as wide as the chips, and at least as wide as the row, so a short
        // row sits centred and a long one scrolls.
        let content = idleWordScroll.contentLayoutGuide
        let frame = idleWordScroll.frameLayoutGuide
        let fitWidth = idleWordContent.widthAnchor.constraint(equalToConstant: 0)
        fitWidth.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            idleWordScroll.topAnchor.constraint(equalTo: topAnchor),
            idleWordScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            idleWordScroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            idleWordScroll.bottomAnchor.constraint(equalTo: bottomAnchor),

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

    private func setupIdleDigitRow() {
        idleDigitRow.axis = .horizontal
        idleDigitRow.spacing = 0
        idleDigitRow.alignment = .fill
        idleDigitRow.distribution = .fillEqually
        idleDigitRow.isHidden = true
        idleDigitRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(idleDigitRow)
        NSLayoutConstraint.activate([
            idleDigitRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            idleDigitRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            idleDigitRow.topAnchor.constraint(equalTo: topAnchor),
            idleDigitRow.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        let tap = UITapGestureRecognizer(target: self, action: #selector(idleDigitTapGesture(_:)))
        idleDigitRow.addGestureRecognizer(tap)
    }

    // The candidate chips own the row again: whichever idle content was up goes away.
    private func showChipRow() {
        hideIdleWords()
        hideIdleDigits()
        scrollView.isHidden = false
    }

    private func hideChipRow() {
        scrollView.isHidden = true
        quickAccessItems = []
        onQuickAccessSelected = nil
        pool.setQuickAccessFeedbackEnabled(false, for: [])
        pool.sync(count: 0, in: stack)
        tappableLabels = []
        savedWords = []
    }

    private func hideIdleWords() {
        guard !idleWordScroll.isHidden else { return }
        idleWordScroll.isHidden = true
        idleWords = []
        onIdleWordTap = nil
        onIdleWordLongPress = nil
        idleWordPool.forEach { $0.isHidden = true }
    }

    private func hideIdleDigits() {
        guard !idleDigitRow.isHidden else { return }
        idleDigitRow.isHidden = true
        onDigitSelected = nil
        digitPool.setQuickAccessFeedbackEnabled(false, for: [])
        digitPool.sync(count: 0, in: idleDigitRow)
    }

    // Center the chips while they all fit; once they overflow, apply the normal
    // edge inset so the row left-aligns and scrolls. Recomputed whenever the chip
    // set or the row width changes.
    override func layoutSubviews() {
        super.layoutSubviews()
        // Measure the chips directly: the stack isn't sized until the scroll view's
        // own layout pass (which runs after ours), so stack.bounds is stale here.
        let contentWidth = stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        let inset = CandidateRowLayout.centeringInset(
            contentWidth: contentWidth,
            availableWidth: bounds.width,
            edgeInset: Self.edgeInset
        )
        if scrollView.contentInset.left != inset {
            scrollView.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        }
    }

    // MARK: - Chips

    private func rebuild(
        candidates: [String],
        personal: [Bool],
        selectedIndex: Int?,
        presentation: CandidateRowPresentation
    ) {
        let visible = pool.sync(count: candidates.count, in: stack)
        for (idx, label) in visible.enumerated() {
            let selected = selectedIndex == idx
            let font = UIFont.systemFont(ofSize: 18, weight: selected ? .semibold : .regular)
            let color: UIColor = presentation == .charPick ? .label : (selected ? .label : .secondaryLabel)
            let text = CandidateDisplayText.text(for: candidates[idx])
            if personal.indices.contains(idx) && personal[idx] {
                label.attributedText = StripView.starred(text, attributes: [.font: font, .foregroundColor: color])
            } else {
                label.attributedText = nil
                label.text = text
                label.font = font
                label.textColor = color
            }
        }
        tappableLabels = visible
        // Chip set changed → recompute the centering / edge inset.
        setNeedsLayout()
        if let selectedIndex {
            scrollSelectedIntoView(selectedIndex: selectedIndex, in: visible)
        }
    }

    private func scrollSelectedIntoView(selectedIndex: Int, in labels: [UILabel]) {
        guard labels.indices.contains(selectedIndex) else { return }
        // Deferred so Auto Layout has resolved the label frame first.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let label = labels[selectedIndex]
            let rect = self.scrollView.convert(label.frame, from: self.stack)
            self.scrollView.scrollRectToVisible(rect, animated: false)
        }
    }

    // MARK: - Tap

    func handleTap(at point: CGPoint, in coordinateSpace: UIView) {
        if !idleDigitRow.isHidden {
            let pointInDigits = idleDigitRow.convert(point, from: coordinateSpace)
            let frames = idleDigitLabels.map { $0.frame }
            if let index = StripView.segmentIndex(at: pointInDigits, labelFrames: frames) {
                onDigitSelected?(QuickAccessSpec.digits[index])
            }
            return
        }
        let pointInStack = stack.convert(point, from: coordinateSpace)
        let frames = tappableLabels.map { $0.frame }
        if let index = StripView.segmentIndex(at: pointInStack, labelFrames: frames) {
            if quickAccessItems.indices.contains(index) {
                onQuickAccessSelected?(quickAccessItems[index])
            } else {
                onCandidateSelected?(index)
            }
        }
    }

    @objc private func rowTapped(_ gr: UITapGestureRecognizer) {
        handleTap(at: gr.location(in: stack), in: stack)
    }

    @objc private func idleDigitTapGesture(_ gr: UITapGestureRecognizer) {
        handleTap(at: gr.location(in: idleDigitRow), in: idleDigitRow)
    }

    // MARK: - Next-word row taps

    // The chip under `point` (in this row's space), if any.
    private func idleWordIndex(at point: CGPoint) -> Int? {
        let frames = idleWordChips.map { $0.convert($0.bounds, to: self) }
        return StripView.segmentIndex(at: point, labelFrames: frames)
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
            onIdleRowLongPressed?()
        }
    }

    @objc private func idleWordTapGesture(_ gr: UITapGestureRecognizer) {
        idleWordTapped(at: gr.location(in: self))
    }

    @objc private func idleWordLongPressGesture(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        idleWordLongPressed(at: gr.location(in: self))
    }

    // MARK: - Long-press → Forget card

    // A long-press on a ★ chip reports its saved word; other chips ignore it.
    func handleLongPress(at point: CGPoint, in coordinateSpace: UIView) {
        guard let index = savedWordIndex(at: point, in: coordinateSpace), let word = savedWords[index] else { return }
        let label = tappableLabels[index]
        onSavedWordLongPress?(word, label.convert(label.bounds, to: self))
    }

    // The long-press begins only on a ★ chip, so a slow press on any other chip stays a tap.
    func savedWordLongPressBegins(at point: CGPoint, in coordinateSpace: UIView) -> Bool {
        savedWordIndex(at: point, in: coordinateSpace) != nil
    }

    // The index of the ★ chip under `point`, if any.
    private func savedWordIndex(at point: CGPoint, in coordinateSpace: UIView) -> Int? {
        let pointInStack = stack.convert(point, from: coordinateSpace)
        guard let index = StripView.segmentIndex(at: pointInStack, labelFrames: tappableLabels.map { $0.frame }),
              savedWords.indices.contains(index), savedWords[index] != nil else { return nil }
        return index
    }

    @objc private func rowLongPressed(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        handleLongPress(at: gr.location(in: stack), in: stack)
    }
}

private enum CandidateDisplayText {
    static func text(for candidate: String) -> String {
        if candidate.unicodeScalars.first?.value == 0x17D2 {
            return "\u{25CC}\(candidate)"
        }
        return candidate
    }
}

// A gesture delegate that lets a recognizer begin only where `begins` says.
final class LongPressGate: NSObject, UIGestureRecognizerDelegate {
    private let begins: (UIGestureRecognizer) -> Bool

    init(_ begins: @escaping (UIGestureRecognizer) -> Bool) {
        self.begins = begins
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        begins(gestureRecognizer)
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
        return CGSize(width: max(size.width + 2 * CandidateRowView.wordChipPadding, Self.minimumWidth), height: size.height)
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
