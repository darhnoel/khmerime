import UIKit

// ForgetCardView
// ==============
// The Forget card and its Undo notice, on the topmost layer of the keyboard root, so both stay
// inside the keyboard. The card (⊘ បំភ្លេច) sits under the long-pressed word, or above it when
// the keyboard has no room below. While it shows it takes every touch: a tap on it forgets, a tap
// anywhere else closes it. The notice covers the row the word sat in and reads
// "បានបំភ្លេច X · មិនធ្វើវិញ"; a long word shortens so Undo always fits. Touches outside the
// notice reach the keys. A plain message takes the notice's place with no Undo. ForgetFlow decides
// what shows; this view draws it and reports taps.

final class ForgetCardView: UIView {

    var onForget: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onUndo: (() -> Void)?

    // Space between the word and the card.
    static let gap: CGFloat = 4
    private static let edgeMargin: CGFloat = 6
    private static let cardHeight: CGFloat = 40
    private static let cardPadding: CGFloat = 16
    // Room either side of the notice's text, and extra touch width either side of Undo.
    private static let noticeInset: CGFloat = 12
    private static let undoSlop: CGFloat = 8
    private static let font = UIFont.systemFont(ofSize: 17, weight: .regular)
    private static let undoColor = UIColor(red: 0xE9 / 255, green: 0x8A / 255, blue: 0x4E / 255, alpha: 1)

    private enum Mode { case hidden, card, notice }
    private var mode = Mode.hidden

    private let cardView = UIView()
    private let cardLabel = UILabel()
    private let noticeView = UIView()
    private let messageLabel = UILabel()
    private let dotLabel = UILabel()
    private let undoLabel = UILabel()
    // The row the notice covers; its frame is read on every layout pass.
    private weak var noticeRow: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("use init(frame:)") }

    // MARK: - Showing

    // The card under `anchor` (a word's frame in this view's space).
    func showCard(under anchor: CGRect) {
        cardLabel.text = ForgetCopy.forgetAction
        let width = cardLabel.intrinsicContentSize.width + 2 * Self.cardPadding
        cardView.frame = Self.cardFrame(
            size: CGSize(width: width, height: Self.cardHeight), anchor: anchor, in: bounds
        )
        cardLabel.frame = cardView.bounds
        noticeRow = nil
        show(.card)
    }

    // The notice for `word` over `row`.
    func showNotice(word: String, over row: UIView) {
        messageLabel.text = ForgetCopy.forgotten(word)
        undoLabel.text = ForgetCopy.undo
        noticeRow = row
        show(.notice)
        setNeedsLayout()
    }

    // `text` alone over `row`: no Undo, and smaller when it is wide.
    func showMessage(_ text: String, over row: UIView) {
        messageLabel.text = text
        undoLabel.text = nil
        noticeRow = row
        show(.notice)
        setNeedsLayout()
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    func hide() {
        noticeRow = nil
        show(.hidden)
    }

    // The card's frame: centred under the anchor inside the bounds; above the anchor when it
    // would run past the bottom.
    static func cardFrame(size: CGSize, anchor: CGRect, in bounds: CGRect) -> CGRect {
        let maxX = bounds.maxX - edgeMargin - size.width
        let x = max(bounds.minX + edgeMargin, min(anchor.midX - size.width / 2, maxX))
        var y = anchor.maxY + gap
        if y + size.height > bounds.maxY { y = anchor.minY - gap - size.height }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    // MARK: - Read by tests

    var cardText: String? { cardLabel.text }
    var cardFrame: CGRect { cardView.frame }
    var noticeFrame: CGRect { noticeView.frame }
    var noticeMessage: String? { messageLabel.text }
    // How far a wide message is shrunk to fit; 1 at full size.
    var messageScale: CGFloat { min(1, messageLabel.frame.width / max(1, messageLabel.intrinsicContentSize.width)) }
    var undoTitle: String? { undoLabel.text }
    var undoFrame: CGRect { undoLabel.frame.offsetBy(dx: noticeView.frame.minX, dy: noticeView.frame.minY) }
    var undoFittingWidth: CGFloat { undoLabel.intrinsicContentSize.width }

    // MARK: - Layout

    private func setup() {
        isHidden = true
        backgroundColor = .clear

        cardView.layer.cornerRadius = 10
        cardView.layer.borderWidth = 1
        cardView.layer.shadowColor = UIColor.black.cgColor
        cardView.layer.shadowOffset = CGSize(width: 0, height: 2)
        cardView.layer.shadowRadius = 4
        cardLabel.font = Self.font
        cardLabel.textAlignment = .center
        cardLabel.textColor = .label
        cardView.addSubview(cardLabel)
        cardView.isAccessibilityElement = true
        cardView.accessibilityTraits = .button
        cardView.accessibilityLabel = ForgetCopy.forgetAction
        addSubview(cardView)

        for label in [messageLabel, dotLabel, undoLabel] {
            label.font = Self.font
            label.numberOfLines = 1
            noticeView.addSubview(label)
        }
        messageLabel.textColor = .label
        messageLabel.lineBreakMode = .byTruncatingTail
        dotLabel.text = " · "
        dotLabel.textColor = .secondaryLabel
        undoLabel.textColor = Self.undoColor
        undoLabel.textAlignment = .center
        undoLabel.isAccessibilityElement = true
        undoLabel.accessibilityTraits = .button
        addSubview(noticeView)

        updateAppearance()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard mode == .notice, let row = noticeRow else { return }
        let frame = row.convert(row.bounds, to: self)
        noticeView.frame = frame
        let hasUndo = undoLabel.text != nil
        dotLabel.isHidden = !hasUndo
        undoLabel.isHidden = !hasUndo
        messageLabel.adjustsFontSizeToFitWidth = !hasUndo
        messageLabel.minimumScaleFactor = hasUndo ? 0 : 0.7
        guard hasUndo else {
            let room = frame.width - 2 * Self.noticeInset
            let width = min(messageLabel.intrinsicContentSize.width, room)
            messageLabel.frame = CGRect(x: (frame.width - width) / 2, y: 0, width: width, height: frame.height)
            undoLabel.frame = .zero
            return
        }
        let undoWidth = undoLabel.intrinsicContentSize.width + 2 * Self.undoSlop
        let dotWidth = dotLabel.intrinsicContentSize.width
        let room = max(0, frame.width - 2 * Self.noticeInset - dotWidth - undoWidth)
        let messageWidth = min(messageLabel.intrinsicContentSize.width, room)
        var x = max(Self.noticeInset, (frame.width - messageWidth - dotWidth - undoWidth) / 2)
        messageLabel.frame = CGRect(x: x, y: 0, width: messageWidth, height: frame.height)
        x += messageWidth
        dotLabel.frame = CGRect(x: x, y: 0, width: dotWidth, height: frame.height)
        x += dotWidth
        undoLabel.frame = CGRect(x: x, y: 0, width: undoWidth, height: frame.height)
    }

    private func show(_ next: Mode) {
        mode = next
        isHidden = next == .hidden
        cardView.isHidden = next != .card
        noticeView.isHidden = next != .notice
        cardView.alpha = 1
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateAppearance()
    }

    private func updateAppearance() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        cardView.backgroundColor = GlassColorSpec.pressedBackground(isDark: isDark).withAlphaComponent(1)
        cardView.layer.borderColor = GlassColorSpec.borderColor(isDark: isDark).cgColor
        cardView.layer.shadowOpacity = isDark ? 0.24 : 0.14
        // The keyboard tint made solid, so the row underneath does not show through.
        noticeView.backgroundColor = GlassColorSpec.keyboardBackground(isDark: isDark).withAlphaComponent(1)
    }

    // MARK: - Touches

    // The card takes every touch; the notice only its own; hidden, none.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        switch mode {
        case .hidden: return false
        case .card: return bounds.contains(point)
        case .notice: return noticeView.frame.contains(point)
        }
    }

    // A tap at `point` in this view's space.
    func handleTap(at point: CGPoint) {
        switch mode {
        case .hidden:
            return
        case .card:
            if cardView.frame.contains(point) { onForget?() } else { onDismiss?() }
        case .notice:
            if undoFrame.contains(point) { onUndo?() }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if mode == .card, let point = touches.first?.location(in: self), cardView.frame.contains(point) {
            cardView.alpha = 0.7
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        cardView.alpha = 1
        guard let point = touches.first?.location(in: self) else { return }
        handleTap(at: point)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cardView.alpha = 1
    }
}
