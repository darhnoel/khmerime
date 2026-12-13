import UIKit

protocol KeyboardCandidateRowDisplaying: AnyObject {
    func render(_ state: IosRenderState, presentation: CandidateRowPresentation)
    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void)
    func clear()
    // A long-press on a ★ chip: the saved word (the roman it was matched on and the Khmer) and the
    // chip's frame in the row's space.
    var onSavedWordLongPress: ((PersonalWord, CGRect) -> Void)? { get set }
}

extension KeyboardCandidateRowDisplaying {
    func showQuickAccess(_ items: [QuickAccessItem], onSelected: @escaping (QuickAccessItem) -> Void) {}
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

    var onCandidateSelected: ((Int) -> Void)?
    var onSavedWordLongPress: ((PersonalWord, CGRect) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    // MARK: - Public API

    func render(_ state: IosRenderState, presentation: CandidateRowPresentation = .composition) {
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

    func clear() {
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
