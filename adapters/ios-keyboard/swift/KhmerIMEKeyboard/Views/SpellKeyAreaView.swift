import UIKit

// SpellKeyAreaView
// ================
// The alphabet-order spelling keyboard that takes the candidate row's and the key layers' place
// while spelling a personal word: a tab row in the candidate row's slot (ក ខ គ | ា ិ ់ | ឥ ១ ។,
// or the parts of the selected syllable), then the selected tab's key rows in the key area, so
// the keyboard keeps its height. No space key and no key preview popup: it draws only inside its
// own area. Mirrors the Android SpellKeyAreaView.

final class SpellKeyAreaView: UIView {

    var onTab: ((UInt8) -> Void)?
    var onPart: ((Int) -> Void)?
    var onText: ((String) -> Void)?
    var onCoeng: (() -> Void)?
    var onBackspace: (() -> Void)?

    private let tabRowHeight: CGFloat
    private let tabRow = UIView()
    private let keyRows = UIView()
    private var tabViews: [SpellKeyView] = []
    // True while the tab row shows the selected syllable's parts instead of the tabs.
    private var showsParts = false
    private var rows: [[UIView]] = []
    private var rowKeys: [[IosSpellKey]] = []

    // The (tab, armed) the key rows were built for; rows rebuild only when it changes.
    private var builtFor: (tab: UInt8, armed: Bool)?

    // Parts take one vowel-key width each: up to 8 across.
    private static let partSlots: CGFloat = 8
    private static let keyInset = UIEdgeInsets(top: 4, left: 3, bottom: 4, right: 3)

    init(tabRowHeight: CGFloat) {
        self.tabRowHeight = tabRowHeight
        super.init(frame: .zero)
        backgroundColor = .clear
        addSubview(tabRow)
        addSubview(keyRows)
    }

    required init?(coder: NSCoder) { fatalError("use init(tabRowHeight:)") }

    func render(_ snapshot: IosSpellSnapshot) {
        renderTabRow(snapshot)
        if builtFor?.tab != snapshot.tab || builtFor?.armed != snapshot.coengArmed {
            builtFor = (snapshot.tab, snapshot.coengArmed)
            renderKeyRows(tab: snapshot.tab, coengArmed: snapshot.coengArmed)
        }
        setNeedsLayout()
    }

    // The keys drawn for testing and accessibility: one label per key, row by row.
    var keyLabels: [[String]] {
        rows.map { row in row.map { ($0 as? SpellKeyView)?.label ?? "⌫" } }
    }

    // MARK: - Tab row

    private func renderTabRow(_ snapshot: IosSpellSnapshot) {
        tabViews.forEach { $0.removeFromSuperview() }
        showsParts = snapshot.selectedSyllable != nil && !snapshot.parts.isEmpty
        if showsParts {
            tabViews = snapshot.parts.enumerated().map { index, part in
                let look: SpellKeyView.Look = snapshot.selectedPart.map { Int($0) } == index ? .accent : .tab
                return SpellKeyView(label: SpellKeyRowSpec.keyLabel(part, coengArmed: false), look: look) { [weak self] in
                    self?.onPart?(index)
                }
            }
        } else {
            tabViews = SpellCopy.tabs.enumerated().map { index, label in
                let look: SpellKeyView.Look = Int(snapshot.tab) == index ? .tabSelected : .tab
                return SpellKeyView(label: label, look: look, fontSize: 15) { [weak self] in
                    self?.onTab?(UInt8(index))
                }
            }
        }
        tabViews.forEach { tabRow.addSubview($0) }
    }

    // MARK: - Key rows

    private func renderKeyRows(tab: UInt8, coengArmed: Bool) {
        rows.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        rowKeys = SpellKeyRowSpec.layout(tab: tab)
        rows = rowKeys.map { keys in keys.map { keyView($0, coengArmed: coengArmed) } }
        rows.flatMap { $0 }.forEach { keyRows.addSubview($0) }
    }

    private func keyView(_ key: IosSpellKey, coengArmed: Bool) -> UIView {
        switch key.kind {
        case "backspace":
            let button = BackspaceButton()
            button.setTitle("⌫", for: .normal)
            KeyStyle.applySpecial(button)
            button.onTap = { [weak self] in self?.onBackspace?() }
            button.onHoldFire = { [weak self] in self?.onBackspace?() }
            return button
        case "coeng":
            return SpellKeyView(
                label: SpellKeyRowSpec.keyLabel("\u{17D2}", coengArmed: false),
                look: coengArmed ? .accent : .plain
            ) { [weak self] in self?.onCoeng?() }
        default:
            let text = key.text ?? ""
            let inert = SpellKeyRowSpec.isInert(text, coengArmed: coengArmed)
            return SpellKeyView(
                label: SpellKeyRowSpec.keyLabel(text, coengArmed: coengArmed),
                look: inert ? .dimmed : .plain
            ) { [weak self] in
                guard !inert else { return }
                self?.onText?(text)
            }
        }
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        tabRow.frame = CGRect(x: 0, y: 0, width: bounds.width, height: tabRowHeight)
        keyRows.frame = CGRect(x: 0, y: tabRowHeight, width: bounds.width, height: max(bounds.height - tabRowHeight, 0))

        // Tabs share the row equally; parts take one vowel-key width each, left-aligned.
        let slot = showsParts
            ? tabRow.bounds.width / Self.partSlots
            : tabRow.bounds.width / CGFloat(max(tabViews.count, 1))
        for (index, view) in tabViews.enumerated() {
            view.frame = CGRect(x: CGFloat(index) * slot, y: 0, width: slot, height: tabRowHeight)
                .inset(by: UIEdgeInsets(top: 5, left: 3, bottom: 5, right: 3))
        }

        guard !rows.isEmpty else { return }
        let rowHeight = keyRows.bounds.height / CGFloat(rows.count)
        for (rowIndex, views) in rows.enumerated() {
            let widths = SpellKeyRowSpec.columnWidths(rowKeys[rowIndex], totalWidth: keyRows.bounds.width)
            var x: CGFloat = 0
            for (index, view) in views.enumerated() {
                let width = widths.indices.contains(index) ? widths[index] : 0
                view.frame = CGRect(x: x, y: CGFloat(rowIndex) * rowHeight, width: width, height: rowHeight)
                    .inset(by: Self.keyInset)
                x += width
            }
        }
    }
}

// SpellKeyView
// ============
// A glass keycap with a Khmer label, drawn like GlassKeyView. The tab row uses the same view as
// rounded pills. Fires on lift inside the key.
final class SpellKeyView: UIView {

    enum Look { case plain, dimmed, accent, tab, tabSelected }

    // The mockup's blue for the subscript toggle and the selected part.
    static let accentFill = UIColor(red: 0x7B / 255, green: 0xAA / 255, blue: 0xF7 / 255, alpha: 1)

    let label: String
    let look: Look
    private let fontSize: CGFloat
    private let onTap: () -> Void
    private var held = false

    private static let haptic: UIImpactFeedbackGenerator = {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        return generator
    }()

    init(label: String, look: Look, fontSize: CGFloat = 20, onTap: @escaping () -> Void) {
        self.label = label
        self.look = look
        self.fontSize = fontSize
        self.onTap = onTap
        super.init(frame: .zero)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityLabel = label
        accessibilityTraits = look == .dimmed ? [.button, .notEnabled] : .button
    }

    required init?(coder: NSCoder) { fatalError("use init(label:look:onTap:)") }

    override func draw(_ rect: CGRect) {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let isPill = look == .tab || look == .tabSelected
        let radius = isPill ? bounds.height / 2 : GlassColorSpec.keyCornerRadius(height: bounds.height)
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius)

        let fill: UIColor
        if held && look != .dimmed {
            fill = GlassColorSpec.pressedBackground(isDark: isDark)
        } else {
            switch look {
            case .accent: fill = Self.accentFill
            case .tabSelected: fill = GlassColorSpec.pressedBackground(isDark: isDark)
            case .tab: fill = GlassColorSpec.backgroundColor(isDark: isDark).withAlphaComponent(0.35)
            case .plain, .dimmed: fill = GlassColorSpec.backgroundColor(isDark: isDark)
            }
        }
        fill.setFill()
        path.fill()
        if look == .plain || look == .dimmed {
            GlassColorSpec.borderColor(isDark: isDark).setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        var textColor: UIColor
        switch look {
        case .accent: textColor = UIColor(white: 0.07, alpha: 1)
        case .tab: textColor = .secondaryLabel
        default: textColor = isDark ? .white : .black
        }
        if look == .dimmed { textColor = textColor.withAlphaComponent(0.3) }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize),
            .foregroundColor: textColor,
        ]
        let size = (label as NSString).size(withAttributes: attributes)
        let origin = CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        (label as NSString).draw(at: origin, withAttributes: attributes)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if look != .dimmed {
            UIDevice.current.playInputClick()
            Self.haptic.impactOccurred(intensity: 0.5)
        }
        held = true
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        held = false
        setNeedsDisplay()
        if let touch = touches.first, bounds.contains(touch.location(in: self)) { onTap() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        held = false
        setNeedsDisplay()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsDisplay()
    }
}
