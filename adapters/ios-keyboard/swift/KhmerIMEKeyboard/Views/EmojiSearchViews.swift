import UIKit

// Emoji search views
// ==================
// EmojiSearchBarView: row 2 while the panel is open, an empty rounded field with a magnifier; a tap
//   starts the search.
// EmojiSearchFieldView: row 1 while searching, ‹ and the field holding the query: the Khmer (the
//   word being typed in its first spelling), the caret, then that word's roman, small and grey.

enum EmojiSearchStyle {
    // White in light mode, a raised grey in dark mode.
    static let fieldColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.32, alpha: 1) : .white
    }

    static func magnifier() -> UIImageView {
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let view = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: config))
        view.tintColor = .secondaryLabel
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }

    /// A rounded field holding `content` (magnifier first) and filling its row with `insets`.
    static func field(holding content: [UIView]) -> UIView {
        let field = UIView()
        field.backgroundColor = fieldColor
        field.layer.cornerCurve = .continuous
        let stack = UIStackView(arrangedSubviews: content)
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        field.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: field.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: field.topAnchor),
            stack.bottomAnchor.constraint(equalTo: field.bottomAnchor),
        ])
        return field
    }
}

final class EmojiSearchBarView: UIView {
    var onTap: (() -> Void)?
    private let field = EmojiSearchStyle.field(holding: [EmojiSearchStyle.magnifier()])

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.isUserInteractionEnabled = false
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        isAccessibilityElement = true
        accessibilityLabel = "Search emoji"
        accessibilityTraits = [.button, .searchField]
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        field.layer.cornerRadius = field.bounds.height / 2
    }

    override func accessibilityActivate() -> Bool {
        onTap?()
        return true
    }

    @objc private func tapped() { onTap?() }
}

final class EmojiSearchFieldView: UIView {
    var onBack: (() -> Void)?
    let backButton = UIButton(type: .system)
    private let label = UILabel()
    private let caretView = UIView()
    private(set) var caretOffset = 0
    private static let khmerFont = UIFont.systemFont(ofSize: 20)
    private static let romanFont = UIFont.systemFont(ofSize: 14)
    private lazy var field = EmojiSearchStyle.field(holding: [EmojiSearchStyle.magnifier(), label])

    var text: String { label.attributedText?.string ?? "" }
    var attributedText: NSAttributedString? { label.attributedText }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let config = UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)
        backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: config), for: .normal)
        backButton.tintColor = .label
        backButton.accessibilityLabel = "Back"
        backButton.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchUpInside)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backButton)

        label.font = Self.khmerFont
        label.textColor = .label
        label.lineBreakMode = .byTruncatingHead
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.isAccessibilityElement = true
        field.accessibilityLabel = "Search emoji"
        field.accessibilityTraits = .searchField
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)

        caretView.backgroundColor = .systemBlue
        caretView.isUserInteractionEnabled = false
        field.addSubview(caretView)

        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            backButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 36),
            backButton.heightAnchor.constraint(equalToConstant: 44),
            field.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.heightAnchor.constraint(equalToConstant: 40),
        ])
        startBlinking()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    /// The Khmer in the normal colour, then a space and the roman small and grey; the caret after
    /// the Khmer.
    func show(_ display: EmojiQueryDisplay) {
        let shown = NSMutableAttributedString(
            string: display.khmer, attributes: [.font: Self.khmerFont, .foregroundColor: UIColor.label]
        )
        if !display.roman.isEmpty {
            shown.append(NSAttributedString(
                string: " " + display.roman, attributes: [.font: Self.romanFont, .foregroundColor: UIColor.secondaryLabel]
            ))
        }
        label.attributedText = shown
        field.accessibilityValue = shown.string
        caretOffset = display.khmer.utf16.count
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        field.layer.cornerRadius = field.bounds.height / 2
        field.layoutIfNeeded()
        // The caret sits after the text before it, clamped to the label.
        let shown = label.attributedText ?? NSAttributedString()
        let width = shown.attributedSubstring(from: NSRange(location: 0, length: min(caretOffset, shown.length))).size().width
        let x = label.frame.minX + min(width, label.frame.width)
        caretView.frame = CGRect(x: x + 1, y: (field.bounds.height - 24) / 2, width: 2, height: 24)
    }

    private func startBlinking() {
        let blink = CABasicAnimation(keyPath: "opacity")
        blink.fromValue = 1
        blink.toValue = 0
        blink.duration = 0.5
        blink.autoreverses = true
        blink.repeatCount = .infinity
        blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        caretView.layer.add(blink, forKey: "blink")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, caretView.layer.animation(forKey: "blink") == nil { startBlinking() }
    }
}
