import UIKit

// PhraseWheelView (ADR-0015)
// ==========================
// A horizontal row of the *alternative* Phrase Candidates — the whole-phrase Khmer
// hypotheses other than the selected one, which the strip already shows. Centered
// when the cards fit, left-padded + horizontally scrollable when they overflow
// (reusing CandidateRowLayout). Tapping a card selects that phrase for preview;
// holding a card commits it at once (a ★ card's hold opens its Forget card instead).
// Conforms to KeyboardCandidateRowDisplaying so it occupies the candidate-row slot.

final class PhraseWheelView: UIView, KeyboardCandidateRowDisplaying {

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let pool = StripLabelPool()
    private var tappableLabels: [UILabel] = []

    // Left/right breathing room so cards never touch the screen edge when they overflow.
    private static let edgeInset: CGFloat = 16

    /// Tapping a card selects Phrase Candidate `index` — it becomes the strip's
    /// preview; Space/Enter then commit it. Tapping never commits (ADR-0015).
    var onPhraseSelected: ((Int) -> Void)?
    /// Holding a plain card commits Phrase Candidate `index` in one step (no Space/Enter).
    var onPhraseCommitted: ((Int) -> Void)?
    var onSavedWordLongPress: ((PersonalWord, CGRect) -> Void)?
    // Lets the long-press begin only on a card (the recognizer holds its delegate weakly).
    private lazy var cardGate = LongPressGate { [weak self] recognizer in
        guard let self else { return false }
        return self.longPressBegins(at: recognizer.location(in: self.stack), in: self.stack)
    }
    // Parallel to the cards: the saved word behind a ★ card, else nil.
    private var savedWords: [PersonalWord?] = []

    /// Whether there is anything to show (≥1 alternative). The surface hides the row
    /// entirely when false, so the strip stands alone.
    var hasAlternatives: Bool { !tappableLabels.isEmpty }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    // MARK: - Public API

    func render(_ state: IosRenderState, presentation: CandidateRowPresentation = .composition) {
        // Alternatives only — the strip owns the selected hypothesis.
        let selectedIndex = Int(state.selectedPhraseIndex)
        let alternatives = state.phraseCandidates.enumerated()
            .filter { index, _ in index != selectedIndex }
            // ★ marks a saved personal word; ✦ a phrase contributed by an optional model provider.
            // Prepended to the text only — no layout change, safe for the strip's glyph stack.
            .map { index, phrase in
                let marker = CandidateMarker.forChip(
                    personal: phrase.personal, fromModel: phrase.fromModel, lexiconVerified: phrase.lexiconVerified
                )
                return (
                    index: index,
                    text: CandidateMarker.marked(phrase.text, marker),
                    markerColor: marker?.color
                )
            }
        rebuild(alternatives: alternatives)
        savedWords = alternatives.map { alternative in
            let phrase = state.phraseCandidates[alternative.index]
            guard phrase.personal else { return nil }
            return PersonalWord(roman: StripPresentationSpec.phraseRoman(state: state, index: alternative.index), khmer: phrase.text)
        }
    }

    func clear() {
        rebuild(alternatives: [])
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
        stack.spacing = 16
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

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
        longPress.delegate = cardGate
        stack.addGestureRecognizer(longPress)
    }

    // Center the cards while they all fit; once they overflow, fall back to the edge
    // inset so the row left-aligns (with left breathing room) and scrolls. Same math
    // as the candidate row.
    override func layoutSubviews() {
        super.layoutSubviews()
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

    // MARK: - Cards

    private func rebuild(alternatives: [(index: Int, text: String, markerColor: UIColor?)]) {
        tappableLabels = pool.sync(count: alternatives.count, in: stack)
        for (index, label) in tappableLabels.enumerated() {
            let alternative = alternatives[index]
            label.font = .systemFont(ofSize: 20, weight: .regular)
            label.textColor = .label
            if let markerColor = alternative.markerColor {
                let text = NSMutableAttributedString(
                    string: alternative.text,
                    attributes: [.foregroundColor: UIColor.label]
                )
                text.addAttribute(.foregroundColor, value: markerColor, range: NSRange(location: 0, length: 1))
                label.attributedText = text
            } else {
                label.attributedText = nil
                label.text = alternative.text
            }
            label.tag = alternatives[index].index
        }
        setNeedsLayout()
    }

    // MARK: - Tap → select

    @objc private func rowTapped(_ gr: UITapGestureRecognizer) {
        let point = gr.location(in: stack)
        let frames = tappableLabels.map { $0.frame }
        if let index = StripView.segmentIndex(at: point, labelFrames: frames) {
            onPhraseSelected?(tappableLabels[index].tag)
        }
    }

    // MARK: - Long-press → commit (plain card) or Forget card (★ card)

    // A hold on a ★ card reports its saved word (Forget card); on any other card it commits
    // that card's phrase.
    func handleLongPress(at point: CGPoint, in coordinateSpace: UIView) {
        guard let index = cardIndex(at: point, in: coordinateSpace) else { return }
        let label = tappableLabels[index]
        if savedWords.indices.contains(index), let word = savedWords[index] {
            onSavedWordLongPress?(word, label.convert(label.bounds, to: self))
        } else {
            onPhraseCommitted?(label.tag)
        }
    }

    // The long-press begins on a card; a press between cards stays with the row.
    func longPressBegins(at point: CGPoint, in coordinateSpace: UIView) -> Bool {
        cardIndex(at: point, in: coordinateSpace) != nil
    }

    // The index of the card under `point`, if any.
    private func cardIndex(at point: CGPoint, in coordinateSpace: UIView) -> Int? {
        let pointInStack = stack.convert(point, from: coordinateSpace)
        return StripView.segmentIndex(at: pointInStack, labelFrames: tappableLabels.map { $0.frame })
    }

    @objc private func rowLongPressed(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        handleLongPress(at: gr.location(in: stack), in: stack)
    }
}
