import UIKit

// EmojiPanelView
// ==============
// Covers the key area while the emoji panel is open: the emoji grid (8 across, scrolling through
// the sections) in the top three key rows, and the bottom row ABC · 9 section buttons · ⌫.
// Built on the first ☺ tap; the grid is a reusing UICollectionView, so only the visible cells exist.
// Knows nothing of the session: taps go out through the callbacks; the controller wires ⌫.

final class EmojiPanelView: UIView {

    var onEmoji: ((String) -> Void)?
    var onABC: (() -> Void)?

    let collectionView: UICollectionView
    let abcKey = GlassKeyButton(frame: .zero)
    let sectionButtons = EmojiSectionKind.all.map { EmojiSectionButton(kind: $0) }
    let backspaceKey = BackspaceButton()

    private(set) var sections: [EmojiSection] = []
    private(set) var currentSection: EmojiSectionKind?

    private let layout: EmojiPanelLayout
    private let gridLayout = UICollectionViewFlowLayout()
    private let isIPad: Bool
    private var laidOutWidth: CGFloat = 0
    // A section button scrolls the grid itself; the scroll must not pick another section meanwhile.
    private var isJumping = false

    init(metrics: KeyboardLayoutMetrics, isIPad: Bool) {
        layout = EmojiPanelLayout(metrics: metrics)
        self.isIPad = isIPad
        gridLayout.scrollDirection = .vertical
        gridLayout.minimumLineSpacing = 0
        gridLayout.minimumInteritemSpacing = 0
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: gridLayout)
        super.init(frame: .zero)
        backgroundColor = .clear

        collectionView.backgroundColor = .clear
        collectionView.showsVerticalScrollIndicator = false
        collectionView.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.reuseIdentifier)
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collectionView)

        let bottomRow = makeBottomRow(metrics: metrics)
        bottomRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomRow)

        NSLayoutConstraint.activate([
            bottomRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: metrics.keyHorizontalInset),
            bottomRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -metrics.keyHorizontalInset),
            bottomRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -metrics.keyBottomInset),
            bottomRow.heightAnchor.constraint(equalToConstant: layout.keyRowHeight),

            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: metrics.keyHorizontalInset),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -metrics.keyHorizontalInset),
            collectionView.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -metrics.rowSpacing / 2),
            collectionView.heightAnchor.constraint(equalToConstant: layout.gridHeight),
        ])
    }

    required init?(coder: NSCoder) { fatalError("use init(metrics:isIPad:)") }

    // MARK: - Content

    /// Shows `sections` from the top; the first is the current one.
    func show(_ sections: [EmojiSection]) {
        self.sections = sections
        collectionView.reloadData()
        collectionView.layoutIfNeeded()
        collectionView.setContentOffset(.zero, animated: false)
        let present = Set(sections.map(\.kind))
        for button in sectionButtons { button.isEnabled = present.contains(button.kind) }
        setCurrent(sections.first?.kind)
    }

    /// A section button: the grid jumps to the section's first row.
    func jump(to kind: EmojiSectionKind) {
        guard let index = sections.firstIndex(where: { $0.kind == kind }) else { return }
        collectionView.layoutIfNeeded()
        let top = sectionTop(index)
        let maxOffset = max(collectionView.contentSize.height - collectionView.bounds.height, 0)
        isJumping = true
        collectionView.setContentOffset(CGPoint(x: 0, y: min(top, maxOffset)), animated: false)
        isJumping = false
        setCurrent(kind)
    }

    private func setCurrent(_ kind: EmojiSectionKind?) {
        currentSection = kind
        for button in sectionButtons { button.isCurrent = button.kind == kind }
    }

    private func sectionTop(_ index: Int) -> CGFloat {
        collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: index))?.frame.minY ?? 0
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = collectionView.bounds.width
        guard width > 0, width != laidOutWidth else { return }
        laidOutWidth = width
        // Whole-point cells; the remainder is split between the two sides.
        let cellWidth = floor(width / CGFloat(EmojiPanelLayout.columns))
        let side = (width - cellWidth * CGFloat(EmojiPanelLayout.columns)) / 2
        gridLayout.itemSize = CGSize(width: cellWidth, height: layout.cellHeight)
        gridLayout.sectionInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        gridLayout.invalidateLayout()
    }

    // MARK: - Bottom row

    private func makeBottomRow(metrics: KeyboardLayoutMetrics) -> UIStackView {
        // ABC: the 123 key's frame and style.
        abcKey.setTitle("ABC", for: .normal)
        KeyStyle.applySpecial(abcKey, isIPad: isIPad)
        abcKey.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        abcKey.widthAnchor.constraint(equalToConstant: metrics.specialKeyWidth).isActive = true
        abcKey.addAction(UIAction { [weak self] _ in self?.onABC?() }, for: .touchUpInside)

        let sectionRow = UIStackView(arrangedSubviews: sectionButtons)
        sectionRow.axis = .horizontal
        sectionRow.distribution = .fillEqually
        sectionRow.setContentHuggingPriority(.init(rawValue: 1), for: .horizontal)
        for button in sectionButtons {
            let kind = button.kind
            button.addAction(UIAction { [weak self] _ in self?.jump(to: kind) }, for: .touchUpInside)
        }

        // ⌫: the return key's frame; the normal ⌫ tap and hold-repeat (wired by the controller).
        backspaceKey.setTitle("⌫", for: .normal)
        KeyStyle.applySpecial(backspaceKey, isIPad: isIPad)
        backspaceKey.widthAnchor.constraint(equalToConstant: metrics.specialKeyWidth).isActive = true

        let row = UIStackView(arrangedSubviews: [abcKey, sectionRow, backspaceKey])
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fill
        return row
    }
}

// MARK: - Grid data

extension EmojiPanelView: UICollectionViewDataSource, UICollectionViewDelegate {
    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emoji.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiCell.reuseIdentifier, for: indexPath)
        (cell as? EmojiCell)?.emoji = sections[indexPath.section].emoji[indexPath.item]
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        onEmoji?(sections[indexPath.section].emoji[indexPath.item])
    }

    // The section button follows the section at the top of the grid.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isJumping, !sections.isEmpty else { return }
        let tops = sections.indices.map(sectionTop)
        guard let index = EmojiPanelLayout.currentSection(sectionTops: tops, offset: scrollView.contentOffset.y) else { return }
        if sections[index].kind != currentSection { setCurrent(sections[index].kind) }
    }
}

// MARK: - Cells and buttons

final class EmojiCell: UICollectionViewCell {
    static let reuseIdentifier = "EmojiCell"

    private let label = UILabel()
    private let pressed = UIView()

    var emoji: String? {
        get { label.text }
        set { label.text = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        pressed.backgroundColor = UIColor.label.withAlphaComponent(0.12)
        pressed.isHidden = true
        pressed.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pressed)
        label.font = .systemFont(ofSize: 30)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            pressed.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            pressed.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            pressed.widthAnchor.constraint(equalTo: contentView.heightAnchor, constant: -8),
            pressed.heightAnchor.constraint(equalTo: contentView.heightAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            label.topAnchor.constraint(equalTo: contentView.topAnchor),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    override var isHighlighted: Bool {
        didSet { pressed.isHidden = !isHighlighted }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pressed.layer.cornerRadius = pressed.bounds.height / 2
    }
}

/// One of the nine section buttons: the section's emoji, dimmed unless it is the current section,
/// which sits on a round grey backdrop.
final class EmojiSectionButton: UIButton {
    let kind: EmojiSectionKind
    private let backdrop = UIView()

    var isCurrent = false {
        didSet { updateLook() }
    }

    override var isEnabled: Bool {
        didSet { updateLook() }
    }

    init(kind: EmojiSectionKind) {
        self.kind = kind
        super.init(frame: .zero)
        setTitle(kind.glyph, for: .normal)
        titleLabel?.font = .systemFont(ofSize: 20)
        accessibilityLabel = kind.accessibilityName
        backdrop.isUserInteractionEnabled = false
        backdrop.backgroundColor = UIColor.label.withAlphaComponent(0.12)
        insertSubview(backdrop, at: 0)
        updateLook()
    }

    required init?(coder: NSCoder) { fatalError("use init(kind:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height) - 4
        backdrop.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        backdrop.layer.cornerRadius = side / 2
        sendSubviewToBack(backdrop)
    }

    private func updateLook() {
        backdrop.isHidden = !isCurrent
        titleLabel?.alpha = 1
        alpha = isCurrent ? 1 : (isEnabled ? 0.5 : 0.3)
        accessibilityTraits = isCurrent ? [.button, .selected] : .button
    }
}

extension EmojiSectionKind {
    /// The section button's glyph.
    var glyph: String {
        switch self {
        case .recent: return "🕘"
        case .category(.smileys): return "😀"
        case .category(.animals): return "🐻"
        case .category(.food): return "🍔"
        case .category(.activities): return "⚽"
        case .category(.travel): return "🚗"
        case .category(.objects): return "💡"
        case .category(.symbols): return "❤️"
        case .category(.flags): return "🏳️"
        }
    }

    /// VoiceOver's name for the section (English for now; Khmer wording to be confirmed).
    var accessibilityName: String {
        switch self {
        case .recent: return "Recent"
        case .category(.smileys): return "Smileys & People"
        case .category(.animals): return "Animals"
        case .category(.food): return "Food"
        case .category(.activities): return "Activities"
        case .category(.travel): return "Travel"
        case .category(.objects): return "Objects"
        case .category(.symbols): return "Symbols"
        case .category(.flags): return "Flags"
        }
    }
}
