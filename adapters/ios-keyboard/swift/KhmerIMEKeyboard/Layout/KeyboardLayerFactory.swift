import UIKit

// KeyboardLayout
// ==============
// Builds the three standard keyboard layers (QWERTY, 123, #+=) and the shared
// bottom row. All views are purely declarative: they know nothing about the
// session; user interactions are forwarded to an injected target through
// selectors owned by KeyboardViewController.swift.
//
// Android equivalent
// ------------------
// These builders correspond to inflating separate layout XMLs (or building
// views programmatically) for each keyboard layer. In Android you would
// typically inflate three layouts and toggle their visibility:
//
//   private fun buildQwertyView(): View = layoutInflater.inflate(R.layout.keyboard_qwerty, root, false)
//   private fun buildNumericView(): View = layoutInflater.inflate(R.layout.keyboard_numeric, root, false)
//   private fun buildSymbolsView(): View = layoutInflater.inflate(R.layout.keyboard_symbols, root, false)
//
// Key row anatomy:
//   QWERTY row 1: q w e r t y u i o p       (10 letter keys, fillEqually; Khmer-mode digit hints)
//   QWERTY row 2:   a s d f g h j k l       (9 letter keys, fillEqually, inset; Khmer-mode mark hints)
//   QWERTY row 3: ✦ z x c v b n m ⌫          (special | letters | special)
//                 English mode: ✦ becomes ⇧ (see applyEnglishShift)
//   Bottom row:   globe | 123 | space (flex) | EN | ⏎
//
//   123 row 3:    #+= | . , ? ! ' | ⌫
//   #+= row 3:    123 | . , ? ! ' | ⌫
//   ABC bottom:   ABC | space (flex) | ⏎      (no period: it's in row 3)

struct KeyboardLayerActions {
    let letter: Selector
    let literal: Selector
    let backspace: Selector
    let space: Selector
    let returnKey: Selector
    let togglePanel: Selector
    let shift: Selector
    let toggleEnglish: Selector
    let numeric: Selector
    let symbols: Selector
    let abc: Selector
    let emoji: Selector
}

struct KeyboardLayerFactory {
    let metrics: KeyboardLayoutMetrics
    let isIPad: Bool
    let target: AnyObject
    let globeKeyTag: Int
    let enKeyTag: Int
    let actions: KeyboardLayerActions

    // MARK: - Adaptive Dimensions

    private var specialKeyW: CGFloat { metrics.specialKeyWidth }
    private var returnKeyW: CGFloat { metrics.returnKeyWidth }
    private var wideSpecialKeyW: CGFloat { metrics.wideSpecialKeyWidth }

    // MARK: - Standard Layers

    func buildQwertyView() -> UIView {
        buildStandardView(rows: [
            makeLetterRow(Self.topLetters, hints: Self.topRowHints),
            makeQwertyRow2(),
            makeQwertyRow3(),
            makeBottomRow(leftLabel: "123", leftAction: actions.numeric, includePeriod: true),
        ])
    }

    func buildNumericView() -> UIView {
        buildStandardView(rows: [
            makeSymbolRow(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]),
            makeSymbolRow(["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""]),
            makeSpecialSideRow(leftLabel: "#+=", leftAction: actions.symbols, leftWidth: wideSpecialKeyW),
            makeBottomRow(leftLabel: "ABC", leftAction: actions.abc, includePeriod: false),
        ])
    }

    func buildSymbolsView() -> UIView {
        buildStandardView(rows: [
            makeSymbolRow(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]),
            makeSymbolRow(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]),
            makeSpecialSideRow(leftLabel: "123", leftAction: actions.numeric, leftWidth: wideSpecialKeyW),
            makeBottomRow(leftLabel: "ABC", leftAction: actions.abc, includePeriod: false),
        ])
    }

    // MARK: - English Shift

    // Tags for the keys English mode redraws in place (no rebuild, so a finger
    // already down on another key during fast typing keeps its touch).
    static let letterKeyTag = SmartKeyTags.letter
    static let shiftSlotKeyTag = SmartKeyTags.shiftSlot
    // The space key of every main layer; the controller adds the slide gesture to these.
    static let spaceKeyTag = 995
    static let emojiKeyTag = SmartKeyTags.emoji

    // The Khmer top row carries the Khmer digits as hints: a hold on Q–P inserts the digit.
    static let topLetters = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    static let topRowHints = QuickAccessSpec.digits.map(\.commitText)

    // The Khmer marks: A..L carry the first nine, Z..N the next six and M the last.
    static let middleLetters = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    static let bottomLetters = ["z", "x", "c", "v", "b", "n", "m"]
    static let middleRowHints = QuickAccessSpec.keyMarks.prefix(middleLetters.count).map(\.commitText)
    static let bottomRowHints = QuickAccessSpec.keyMarks.suffix(bottomLetters.count).map(\.commitText)

    // The Khmer-layer hint of a letter key (`letter` in either case); nil off Q-P, A-L and Z-M.
    static func khmerHint(forLetter letter: String) -> String? {
        khmerHintItem(forLetter: letter)?.commitText
    }

    // The VoiceOver name of the hint: the marks have Unicode names, the digits none.
    static func khmerHintAccessibilityLabel(forLetter letter: String) -> String? {
        khmerHintItem(forLetter: letter)?.accessibilityLabel
    }

    private static func khmerHintItem(forLetter letter: String) -> QuickAccessItem? {
        let letter = letter.lowercased()
        if let index = topLetters.firstIndex(of: letter) { return QuickAccessSpec.digits[index] }
        let marks = QuickAccessSpec.keyMarks
        if let index = middleLetters.firstIndex(of: letter) { return marks[index] }
        if let index = bottomLetters.firstIndex(of: letter) { return marks[middleLetters.count + index] }
        return nil
    }

    // `shift` is non-nil only in English mode: the ✦ key becomes Shift (outline,
    // filled, or caps-lock symbol), the letter keycaps follow the Shift state and the
    // top row drops its digit hints. nil restores Khmer mode: ✦, capital keycaps and hints.
    func applyEnglishShift(_ shift: ShiftState?, to root: UIView) {
        for case let key as GlassKeyButton in root.allDescendants(tag: Self.letterKeyTag) {
            guard let base = key.title(for: .normal)?.lowercased() else { continue }
            let label = shift == .off ? base : base.uppercased()
            key.setTitle(label, for: .normal)
            key.previewLabel = label
            key.hint = shift == nil ? Self.khmerHint(forLetter: base) : nil
            key.hintAccessibilityLabel = shift == nil ? Self.khmerHintAccessibilityLabel(forLetter: base) : nil
        }
        for case let key as GlassKeyButton in root.allDescendants(tag: Self.shiftSlotKeyTag) {
            key.removeTarget(nil, action: nil, for: .touchUpInside)
            guard let shift else {
                key.setImage(nil, for: .normal)
                key.setTitle("✦", for: .normal)
                key.accessibilityLabel = nil
                key.isGlassActive = false
                key.addTarget(target, action: actions.togglePanel, for: .touchUpInside)
                continue
            }
            let symbol: String
            switch shift {
            case .off: symbol = "shift"
            case .once: symbol = "shift.fill"
            case .locked: symbol = "capslock.fill"
            }
            let config = UIImage.SymbolConfiguration(pointSize: isIPad ? 19 : 17, weight: .medium)
            key.setTitle(nil, for: .normal)
            key.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
            key.accessibilityLabel = shift == .locked ? "Caps Lock" : "Shift"
            key.isGlassActive = shift != .off
            key.addTarget(target, action: actions.shift, for: .touchUpInside)
        }
    }

    // MARK: - Shared Bottom Row

    // Used by QWERTY, the panel, and (without period) by 123 and #+=.
    // The globe key is always added but hidden when iOS doesn't require us to
    // show our own switcher (viewWillLayoutSubviews manages show/hide via tag).
    func makeBottomRow(leftLabel: String, leftAction: Selector, includePeriod: Bool) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fill

        // Row order: [leftLabel][☺][space][EN][⏎]. The layer key (123 / ABC) sits bottom-left;
        // the next-keyboard globe lives in the idle tool pill (ADR-0022, revised 2026-12-17).
        // The four side keys share one width, so the space bar sits in the middle.
        // The standalone "." is dropped — it's typeable from the 123 layer.
        _ = includePeriod

        let leftBtn = makeSpecialKey(leftLabel, action: leftAction)
        leftBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        leftBtn.widthAnchor.constraint(equalToConstant: specialKeyW).isActive = true
        row.addArrangedSubview(leftBtn)

        row.addArrangedSubview(makeEmojiKey())

        // Space bar stretches to fill the remaining width.
        let spaceBtn = makeSpecialKey("space", action: actions.space)
        spaceBtn.titleLabel?.font = .systemFont(ofSize: 13)
        spaceBtn.tag = Self.spaceKeyTag
        spaceBtn.setContentHuggingPriority(.init(rawValue: 1), for: .horizontal)
        spaceBtn.setContentCompressionResistancePriority(.init(rawValue: 1), for: .horizontal)
        row.addArrangedSubview(spaceBtn)

        let enBtn = makeSpecialKey("EN", action: actions.toggleEnglish)
        enBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        enBtn.widthAnchor.constraint(equalToConstant: specialKeyW).isActive = true
        enBtn.tag = enKeyTag
        row.addArrangedSubview(enBtn)

        let returnBtn = makeSpecialKey("⏎", action: actions.returnKey)
        returnBtn.widthAnchor.constraint(equalToConstant: specialKeyW).isActive = true
        row.addArrangedSubview(returnBtn)
        return row
    }

    // ☺: an icon key next to 123; a tap opens the emoji panel.
    private func makeEmojiKey() -> UIButton {
        let key = GlassKeyButton(frame: .zero)
        KeyStyle.applySpecial(key, isIPad: isIPad)
        key.setImage(UIImage(systemName: "face.smiling", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)), for: .normal)
        key.tintColor = .label
        key.accessibilityLabel = "Emoji"
        key.tag = Self.emojiKeyTag
        key.widthAnchor.constraint(equalToConstant: specialKeyW).isActive = true
        key.addTarget(target, action: actions.emoji, for: .touchUpInside)
        return key
    }

    // MARK: - Row Builders

    private func makeQwertyRow2() -> UIStackView {
        QwertyCharacterGridRowView.centeredLetterRow(
            Self.middleLetters.map(makeHintedLetterKey),
            spacing: 6
        )
    }

    private func makeQwertyRow3() -> UIView {
        let toggleBtn = makeSpecialKey("✦", action: actions.togglePanel)
        toggleBtn.tag = Self.shiftSlotKeyTag
        let letters = Self.bottomLetters.map(makeHintedLetterKey)
        let backBtn = makeBackspaceButton()

        return QwertyCharacterGridRowView.edgeControlRow(
            leadingControl: toggleBtn,
            letters: letters,
            trailingControl: backBtn,
            spacing: 6
        )
    }

    // Row 3 of 123 and #+=: [leftSpecial | . , ? ! ' | ⌫]
    private func makeSpecialSideRow(leftLabel: String, leftAction: Selector, leftWidth: CGFloat) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fill

        let leftBtn = makeSpecialKey(leftLabel, action: leftAction)
        leftBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        leftBtn.widthAnchor.constraint(equalToConstant: leftWidth).isActive = true

        let mid = makeSymbolRow([".", ",", "?", "!", "'"])
        mid.setContentHuggingPriority(.init(rawValue: 1), for: .horizontal)

        let backBtn = makeBackspaceButton()
        backBtn.widthAnchor.constraint(equalToConstant: specialKeyW).isActive = true

        row.addArrangedSubview(leftBtn)
        row.addArrangedSubview(mid)
        row.addArrangedSubview(backBtn)
        return row
    }

    func makeBackspaceButton() -> BackspaceButton {
        let btn = BackspaceButton()
        btn.setTitle("⌫", for: .normal)
        KeyStyle.applySpecial(btn, isIPad: isIPad)
        return btn
    }

    // MARK: - Key Factories

    func makeLetterRow(_ keys: [String], hints: [String]? = nil) -> UIStackView {
        let row = UIStackView(arrangedSubviews: keys.enumerated().map { index, key in
            makeLetterKey(key, hint: hints?[index])
        })
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fillEqually
        return row
    }

    func makeSymbolRow(_ keys: [String]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: keys.map { makeSymbolKey($0) })
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fillEqually
        return row
    }

    // A hinted key sends its letter on touch-up, and a hold hands the hint to onHintLongPress
    // (the controller wires it to insert the digit or mark).
    func makeLetterKey(_ letter: String, hint: String? = nil, hintLabel: String? = nil) -> UIButton {
        let btn = GlassKeyButton(frame: .zero)
        btn.setTitle(letter.uppercased(), for: .normal)
        btn.previewLabel = letter.uppercased()
        btn.hint = hint
        btn.hintAccessibilityLabel = hintLabel
        btn.tag = Self.letterKeyTag
        KeyStyle.applyLetter(btn, isIPad: isIPad)
        btn.onPress = { [weak target, weak btn] in
            _ = target?.perform(actions.letter, with: btn)
        }
        return btn
    }

    // A letter key carrying its Khmer-layer hint (a mark on A-M).
    private func makeHintedLetterKey(_ letter: String) -> UIButton {
        makeLetterKey(
            letter,
            hint: Self.khmerHint(forLetter: letter),
            hintLabel: Self.khmerHintAccessibilityLabel(forLetter: letter)
        )
    }

    func makeSymbolKey(_ symbol: String) -> UIButton {
        let btn = GlassKeyButton(frame: .zero)
        btn.setTitle(symbol, for: .normal)
        btn.previewLabel = symbol
        KeyStyle.applySymbol(btn, isIPad: isIPad)
        btn.onPress = { [weak target, weak btn] in
            _ = target?.perform(actions.literal, with: btn)
        }
        return btn
    }

    func makeSpecialKey(_ title: String, action: Selector, previewLabel: String? = nil) -> UIButton {
        let btn = GlassKeyButton(frame: .zero)
        btn.setTitle(title, for: .normal)
        btn.previewLabel = previewLabel
        KeyStyle.applySpecial(btn, isIPad: isIPad)
        btn.addTarget(target, action: action, for: .touchUpInside)
        return btn
    }

    // The next-keyboard key. SF Symbol "globe" sized/tinted like the other
    // special keys. A plain GlassKeyButton (not a custom timer button): the
    // controller wires handleInputModeList(from:with:) on .allTouchEvents, and
    // UIKit itself does tap=advance / long-press=picker with live events.
    func makeGlobeKey() -> UIButton {
        let btn = GlassKeyButton(frame: .zero)
        let config = UIImage.SymbolConfiguration(pointSize: isIPad ? 17 : 15, weight: .medium)
        btn.setImage(UIImage(systemName: "globe", withConfiguration: config), for: .normal)
        KeyStyle.applySpecial(btn, isIPad: isIPad)
        btn.tintColor = .label
        btn.accessibilityLabel = "Next Keyboard"
        btn.tag = globeKeyTag
        return btn
    }

    // MARK: - Private Helpers

    // Wraps an array of row views in a vertical UIStackView with standard
    // keyboard insets. All three standard layers share this container.
    private func buildStandardView(rows: [UIView]) -> UIView {
        // KeyAreaView hands taps that land between keys to the nearest key.
        let container = KeyAreaView()
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = metrics.rowSpacing
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: metrics.keyTopInset),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: metrics.keyHorizontalInset),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -metrics.keyHorizontalInset),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -metrics.keyBottomInset),
        ])
        return container
    }
}
