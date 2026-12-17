import UIKit
import XCTest

final class KeyboardLayerFactoryTests: XCTestCase {
    private var target: ActionTarget!
    private var factory: KeyboardLayerFactory!

    override func setUp() {
        super.setUp()
        target = ActionTarget()
        factory = KeyboardLayerFactory(
            metrics: KeyboardLayoutMetrics(device: .phone),
            isIPad: false,
            target: target,
            globeKeyTag: 42,
            enKeyTag: 43,
            actions: ActionTarget.actions
        )
    }

    func test_qwertyLayerBuildsExpectedRowsAndBottomKeys() {
        let layer = factory.buildQwertyView()
        let rows = standardRows(in: layer)

        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(buttonTitles(in: rows[0]), ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"])
        XCTAssertEqual(buttonTitles(in: rows[1]), ["A", "S", "D", "F", "G", "H", "J", "K", "L"])
        // ✦ sits in the shift slot (Android parity) so English mode can turn it
        // into Shift in place; 123 lives in the bottom row in both modes.
        XCTAssertEqual(buttonTitles(in: rows[2]), ["✦", "Z", "X", "C", "V", "B", "N", "M", "⌫"])
        // [123][☺][space][EN][⏎]: 123 sits bottom-left, ☺ (an icon, no title) next to it; the globe
        // lives in the idle pill.
        XCTAssertEqual(buttonTitles(in: rows[3]), ["123", "", "space", "EN", "⏎"])
    }

    // English mode: ✦ becomes Shift in place, giving Apple's English layout.
    // Letters show lowercase until Shift is on.
    func test_englishShiftOff_turnsSparkleIntoShift() {
        let layer = factory.buildQwertyView()
        factory.applyEnglishShift(.off, to: layer)
        let rows = standardRows(in: layer)

        XCTAssertEqual(buttonTitles(in: rows[0]), ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"])
        XCTAssertEqual(buttonTitles(in: rows[2]), ["", "z", "x", "c", "v", "b", "n", "m", "⌫"])
        XCTAssertEqual(buttonTitles(in: rows[3]), ["123", "", "space", "EN", "⏎"])

        let shiftKey = firstButton(in: rows[2])
        XCTAssertNotNil(shiftKey.image(for: .normal), "Shift is drawn as an SF Symbol")
        XCTAssertEqual(shiftKey.accessibilityLabel, "Shift")
        XCTAssertEqual(actionNames(of: shiftKey), ["shiftTapped"])
        XCTAssertFalse((shiftKey as? GlassKeyButton)?.isGlassActive ?? true)
        XCTAssertEqual(actionNames(of: buttonsByTitle(in: rows[3])["123"]!), ["numericTapped"])
    }

    func test_englishShiftOnce_showsCapitalsAndLightsShift() {
        let layer = factory.buildQwertyView()
        factory.applyEnglishShift(.once, to: layer)
        let rows = standardRows(in: layer)

        XCTAssertEqual(buttonTitles(in: rows[1]), ["A", "S", "D", "F", "G", "H", "J", "K", "L"])
        XCTAssertTrue((firstButton(in: rows[2]) as? GlassKeyButton)?.isGlassActive ?? false)
    }

    func test_englishCapsLock_usesCapsLockSymbol() {
        let layer = factory.buildQwertyView()
        factory.applyEnglishShift(.locked, to: layer)
        let shiftKey = firstButton(in: standardRows(in: layer)[2])
        XCTAssertEqual(shiftKey.accessibilityLabel, "Caps Lock")
        XCTAssertTrue((shiftKey as? GlassKeyButton)?.isGlassActive ?? false)
    }

    func test_leavingEnglish_restoresKhmerLayout() {
        let layer = factory.buildQwertyView()
        factory.applyEnglishShift(.locked, to: layer)
        factory.applyEnglishShift(nil, to: layer)
        let rows = standardRows(in: layer)

        XCTAssertEqual(buttonTitles(in: rows[0]), ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"])
        XCTAssertEqual(buttonTitles(in: rows[2]), ["✦", "Z", "X", "C", "V", "B", "N", "M", "⌫"])
        XCTAssertEqual(buttonTitles(in: rows[3]), ["123", "", "space", "EN", "⏎"])
        XCTAssertNil(firstButton(in: rows[2]).image(for: .normal))
        XCTAssertEqual(actionNames(of: firstButton(in: rows[2])), ["togglePanelTapped"])
        XCTAssertEqual(actionNames(of: buttonsByTitle(in: rows[3])["123"]!), ["numericTapped"])
    }

    // The Khmer top row carries the digits as hints (long-press inserts them).
    func test_khmerTopRow_hasDigitHints() {
        let rows = standardRows(in: factory.buildQwertyView())

        XCTAssertEqual(hints(in: rows[0]), QuickAccessSpec.digits.map { Optional($0.commitText) })
        XCTAssertEqual(hints(in: rows[0]).compactMap { $0 }.joined(), "១២៣៤៥៦៧៨៩០")
    }

    func test_englishTopRow_hasNoHints_andKhmerRestoresThem() {
        let layer = factory.buildQwertyView()

        factory.applyEnglishShift(.off, to: layer)
        XCTAssertTrue(hints(in: standardRows(in: layer)[0]).allSatisfy { $0 == nil })

        factory.applyEnglishShift(.once, to: layer)
        XCTAssertTrue(hints(in: standardRows(in: layer)[0]).allSatisfy { $0 == nil })

        factory.applyEnglishShift(nil, to: layer)
        XCTAssertEqual(hints(in: standardRows(in: layer)[0]), QuickAccessSpec.digits.map { Optional($0.commitText) })
    }

    // The Khmer middle and bottom rows carry the 16 marks: A..L the first nine, Z..N the next
    // six, and M the last.
    func test_khmerMiddleAndBottomRows_haveMarkHints() {
        let rows = standardRows(in: factory.buildQwertyView())
        let marks = QuickAccessSpec.keyMarks.map(\.commitText)

        XCTAssertEqual(hints(in: rows[1]), marks[0..<9].map { Optional($0) })
        XCTAssertEqual(KeyboardLayerFactory.middleRowHints, Array(marks[0..<9]))
        XCTAssertEqual(KeyboardLayerFactory.bottomRowHints, Array(marks[9..<16]))
        // ✦ and ⌫ are not letter keys, so the row reads Z X C V B N M.
        XCTAssertEqual(hints(in: rows[2]), marks[9..<16].map { Optional($0) })
        XCTAssertEqual(hints(in: rows[2]).last, "៙", "M carries ៙")
        XCTAssertEqual(KeyboardLayerFactory.khmerHint(forLetter: "h"), "៘")
        XCTAssertEqual(KeyboardLayerFactory.khmerHint(forLetter: "M"), "៙")
        XCTAssertNil(KeyboardLayerFactory.khmerHint(forLetter: "1"))
    }

    func test_markHints_carryTheirAccessibilityLabels() {
        let rows = standardRows(in: factory.buildQwertyView())
        let keys = letterKeys(in: rows[1]) + letterKeys(in: rows[2])

        XCTAssertEqual(keys.map(\.hintAccessibilityLabel), QuickAccessSpec.keyMarks.map(\.accessibilityLabel))
        let h = keys[5]
        XCTAssertEqual(h.hintAccessibilityLabel, "Khmer sign beyyal")
        XCTAssertEqual(h.accessibilityCustomActions?.map(\.name), ["Khmer sign beyyal"])
        var inserted: [String] = []
        h.onHintLongPress = { inserted.append($0) }
        _ = h.accessibilityCustomActions?.first?.actionHandler?(h.accessibilityCustomActions!.first!)
        XCTAssertEqual(inserted, ["៘"], "the action inserts the bare mark")
    }

    func test_englishRows_haveNoMarkHints_andKhmerRestoresThem() {
        let layer = factory.buildQwertyView()
        let marks = QuickAccessSpec.keyMarks.map(\.commitText)

        factory.applyEnglishShift(.off, to: layer)
        XCTAssertTrue(hints(in: standardRows(in: layer)[1]).allSatisfy { $0 == nil })
        XCTAssertTrue(hints(in: standardRows(in: layer)[2]).allSatisfy { $0 == nil })
        XCTAssertTrue(letterKeys(in: standardRows(in: layer)[1]).allSatisfy { $0.accessibilityCustomActions == nil })

        factory.applyEnglishShift(.once, to: layer)
        XCTAssertTrue(hints(in: standardRows(in: layer)[1]).allSatisfy { $0 == nil })

        factory.applyEnglishShift(nil, to: layer)
        XCTAssertEqual(hints(in: standardRows(in: layer)[1]), marks[0..<9].map { Optional($0) })
        XCTAssertEqual(hints(in: standardRows(in: layer)[2]), marks[9..<16].map { Optional($0) })
        XCTAssertEqual(letterKeys(in: standardRows(in: layer)[1]).first?.hintAccessibilityLabel, "Khmer full stop")
    }

    // The owner's rule: the Khmer char is packed nicely inside the key's frame. On the narrowest
    // phone (375 pt) every hint's ink, not only its label, lies inside its key.
    func test_everyMarkHint_fitsInsideItsKey_onAnIPhoneSEWidth() {
        let layer = factory.buildQwertyView()
        layer.frame = CGRect(x: 0, y: 0, width: 375, height: factory.metrics.idleKeyboardHeight)
        layer.layoutIfNeeded()
        let rows = standardRows(in: layer)
        let keys = letterKeys(in: rows[0]) + letterKeys(in: rows[1]) + letterKeys(in: rows[2])
        XCTAssertEqual(keys.count, 26)

        for key in keys {
            key.layoutIfNeeded()
            let hint = key.hint ?? "?"
            XCTAssertGreaterThan(key.bounds.width, 20, "the key was laid out")
            guard let ink = key.hintInkFrame else { XCTFail("\(hint) draws no hint"); continue }
            XCTAssertTrue(key.bounds.contains(ink), "\(hint) ink \(ink) leaves its key \(key.bounds)")
            XCTAssertTrue(
                key.bounds.insetBy(dx: HintFit.margin - 0.01, dy: HintFit.margin - 0.01).contains(ink),
                "\(hint) ink \(ink) crosses the key's \(HintFit.margin) pt margin in \(key.bounds)"
            )
            XCTAssertTrue(key.bounds.contains(key.hintFrame ?? .zero), "\(hint) label leaves its key")
            XCTAssertLessThanOrEqual(key.hintFontSize ?? 99, GlassColorSpec.keyHintFontSize)
        }
    }

    func test_numericAndSymbolsLayersBuildExpectedModeSwitchRows() {
        let numericRows = standardRows(in: factory.buildNumericView())
        let symbolsRows = standardRows(in: factory.buildSymbolsView())

        XCTAssertEqual(buttonTitles(in: numericRows[2]), ["#+=", ".", ",", "?", "!", "'", "⌫"])
        XCTAssertEqual(buttonTitles(in: numericRows[3]), ["ABC", "", "space", "EN", "⏎"])
        XCTAssertEqual(buttonTitles(in: symbolsRows[2]), ["123", ".", ",", "?", "!", "'", "⌫"])
        XCTAssertEqual(buttonTitles(in: symbolsRows[3]), ["ABC", "", "space", "EN", "⏎"])
    }

    func test_visiblePunctuationAndSymbolsRouteThroughLiteralAction() {
        let numericRows = standardRows(in: factory.buildNumericView())
        let symbolButtons = numericRows[0].subviews.compactMap { $0 as? UIButton }
        let literalButtons: [GlassKeyButton] = symbolButtons.compactMap { $0 as? GlassKeyButton }

        literalButtons.forEach { button in
            button.configureForTesting(runner: { _, to, _, onUpdate in onUpdate(to) })
            button.touchesBegan(Set(), with: nil)
        }

        // "." is no longer on the Qwerty row (ADR-0022); the digits still route
        // through the rapid literal touch-down path.
        XCTAssertEqual(target.literalInputs, ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"])
    }

    // The bottom-left key toggles ABC <-> 123 in place; #+= sits above it (as on Android).
    func test_numericLayerModeButtonsKeepTheirActions() {
        let rows = standardRows(in: factory.buildNumericView())
        let row3Buttons = (rows[2] as? UIStackView)?.arrangedSubviews.compactMap { $0 as? UIButton } ?? []
        let bottomButtons = (rows[3] as? UIStackView)?.arrangedSubviews.compactMap { $0 as? UIButton } ?? []

        XCTAssertEqual(row3Buttons.first?.title(for: .normal), "#+=")
        XCTAssertEqual(row3Buttons.first.map(actionNames(on:)), ["symbolsTapped"])
        // Bottom row is [ABC][space][EN][⏎]: ABC where 123 is on the letters layer.
        XCTAssertEqual(bottomButtons[0].title(for: .normal), "ABC")
        XCTAssertEqual(actionNames(on: bottomButtons[0]), ["abcTapped"])
    }

    func test_bottomRowTagsEnAndWiresActionsToTarget() {
        let row = factory.makeBottomRow(leftLabel: "123", leftAction: ActionTarget.actions.numeric, includePeriod: true)
        let buttons = row.arrangedSubviews.compactMap { $0 as? UIButton }

        // Row order: [123][☺][space][EN][⏎]. The globe is in the idle pill, not the key rows.
        XCTAssertFalse(buttons.contains { $0.tag == 42 }, "no globe key in the bottom row")
        XCTAssertEqual(buttons[1].tag, KeyboardLayerFactory.emojiKeyTag)
        XCTAssertEqual(buttons[3].tag, 43, "EN must carry enKeyTag")
        XCTAssertEqual(actionNames(on: buttons[0]), ["numericTapped"])
        XCTAssertEqual(actionNames(on: buttons[2]), ["spaceTapped"])
        XCTAssertEqual(actionNames(on: buttons[3]), ["toggleEnglishTapped"])
        XCTAssertEqual(actionNames(on: buttons[4]), ["returnTapped"])
    }

    // ☺ is an icon key labelled for VoiceOver.
    func test_emojiKeyShowsTheSmileIcon() {
        let row = factory.makeBottomRow(leftLabel: "123", leftAction: ActionTarget.actions.numeric, includePeriod: true)
        let emoji = row.arrangedSubviews.compactMap { $0 as? UIButton }[1]

        XCTAssertNotNil(emoji.image(for: .normal))
        XCTAssertNil(emoji.title(for: .normal))
        XCTAssertEqual(emoji.accessibilityLabel, "Emoji")
    }

    // A tap on ☺ opens the emoji panel.
    func test_emojiKeyOpensTheEmojiPanel() {
        let row = factory.makeBottomRow(leftLabel: "123", leftAction: ActionTarget.actions.numeric, includePeriod: true)
        let emoji = row.arrangedSubviews.compactMap { $0 as? UIButton }[1]

        XCTAssertEqual(actionNames(on: emoji), ["emojiTapped"])
    }

    // Balanced row: the four side keys share one width, so the space bar sits in the middle.
    func test_bottomRowSideKeysShareOneWidth_soSpaceIsCentered() {
        let row = factory.makeBottomRow(leftLabel: "123", leftAction: ActionTarget.actions.numeric, includePeriod: true)
        let buttons = row.arrangedSubviews.compactMap { $0 as? UIButton }
        let widths = [0, 1, 3, 4].map { index in
            buttons[index].constraints.first { $0.firstAttribute == .width }?.constant
        }

        XCTAssertEqual(Set(widths).count, 1, "side key widths: \(widths)")
        XCTAssertNotNil(widths[0])
    }

    func test_globeKeyUsesGlobeSymbolStyledLikeOtherKeys() {
        let globe = factory.makeGlobeKey()

        XCTAssertNotNil(globe.image(for: .normal),
            "globe must use an SF Symbol image, not a text/emoji title")
        XCTAssertNil(globe.title(for: .normal),
            "globe must not carry a text label")
        XCTAssertEqual(globe.tintColor, .label,
            "globe tint must match the other keys' label color")
        XCTAssertEqual(globe.tag, 42, "globe must carry globeKeyTag")
    }

    func test_letterAndSymbolKeysUseNativeButtonsWithNativeFonts() {
        let letter = factory.makeLetterKey("k")
        let symbol = factory.makeSymbolKey("១")

        XCTAssertEqual(letter.buttonType, .custom)
        XCTAssertEqual(symbol.buttonType, .custom)
        XCTAssertEqual(letter.title(for: .normal), "K")
        XCTAssertEqual(symbol.title(for: .normal), "១")
        XCTAssertEqual(letter.titleLabel?.font.pointSize, 17)
        XCTAssertEqual(symbol.titleLabel?.font.pointSize, 17)
    }

    func test_characterProducingKeysGetPreviewLabelsButControlsDoNot() {
        let letter = factory.makeLetterKey("k") as? GlassKeyButton
        let symbol = factory.makeSymbolKey("?") as? GlassKeyButton
        let bottomRow = factory.makeBottomRow(leftLabel: "123", leftAction: ActionTarget.actions.numeric, includePeriod: true)
        let bottomKeys = bottomRow.arrangedSubviews.compactMap { $0 as? GlassKeyButton }

        // Bottom row is [123][☺][space][EN][⏎]; no character keys.
        XCTAssertEqual(letter?.previewLabel, "K")
        XCTAssertEqual(symbol?.previewLabel, "?")
        XCTAssertEqual(bottomKeys.count, 5)
        XCTAssertTrue(bottomKeys.allSatisfy { $0.previewLabel == nil }, "the bottom row holds control keys only")
    }

    func test_qwertyCharacterGridKeepsLettersUniformAndWidensEdgeControls() {
        let layout = QwertyCharacterGridLayout(availableWidth: 390, spacing: 6)

        XCTAssertGreaterThan(layout.row2LeadingSideInset, 0)
        XCTAssertEqual(layout.row2LeadingSideInset, layout.row2TrailingSideInset, accuracy: 0.001)
        XCTAssertEqual(layout.row3LeadingControlWidth, layout.row3TrailingControlWidth, accuracy: 0.001)
        XCTAssertGreaterThan(layout.row3LeadingControlWidth, layout.characterKeyWidth)

        XCTAssertEqual(layout.row1ConsumedWidth, 390, accuracy: 0.001)
        XCTAssertEqual(layout.row2ConsumedWidth, 390, accuracy: 0.001)
        XCTAssertEqual(layout.row3ConsumedWidth, 390, accuracy: 0.001)
    }

    func test_qwertyLayerAppliesCharacterGridAtLayoutTime() {
        let layer = factory.buildQwertyView()
        layer.frame = CGRect(x: 0, y: 0, width: 390, height: 216)
        layer.layoutIfNeeded()

        let buttons = buttonsByTitle(in: layer)

        XCTAssertEqual(buttons["A"]?.bounds.width ?? 0, buttons["Q"]?.bounds.width ?? 0, accuracy: 0.001)
        XCTAssertEqual(buttons["Z"]?.bounds.width ?? 0, buttons["Q"]?.bounds.width ?? 0, accuracy: 0.001)
        // ✦ is the row-3 edge control (123 moved to the bottom row).
        XCTAssertEqual(buttons["✦"]?.bounds.width ?? 0, buttons["⌫"]?.bounds.width ?? 0, accuracy: 0.5)
        XCTAssertGreaterThan(buttons["⌫"]?.bounds.width ?? 0, buttons["Q"]?.bounds.width ?? 0)
        XCTAssertGreaterThan(buttons["A"]?.frame.minX ?? 0, buttons["Q"]?.frame.minX ?? 0)
    }

    func test_keyCornerRadiusFollowsAndroidGlassProportionAfterLayout() {
        let letter = factory.makeLetterKey("k")

        letter.frame = CGRect(x: 0, y: 0, width: 32, height: 44)
        letter.layoutIfNeeded()

        XCTAssertEqual(letter.layer.cornerRadius, 44 * 0.22, accuracy: 0.01)
    }

    private func standardRows(in layer: UIView) -> [UIView] {
        guard let stack = layer.subviews.compactMap({ $0 as? UIStackView }).first else {
            XCTFail("Expected layer to contain a vertical stack")
            return []
        }
        return stack.arrangedSubviews
    }

    private func hints(in view: UIView) -> [String?] {
        if let key = view as? GlassKeyButton, key.tag == KeyboardLayerFactory.letterKeyTag { return [key.hint] }
        guard let stack = view as? UIStackView else { return view.subviews.flatMap(hints) }
        return stack.arrangedSubviews.flatMap(hints)
    }

    private func letterKeys(in view: UIView) -> [GlassKeyButton] {
        if let key = view as? GlassKeyButton, key.tag == KeyboardLayerFactory.letterKeyTag { return [key] }
        guard let stack = view as? UIStackView else { return view.subviews.flatMap(letterKeys) }
        return stack.arrangedSubviews.flatMap(letterKeys)
    }

    private func firstButton(in row: UIView) -> UIButton {
        (row as! UIStackView).arrangedSubviews.first as! UIButton
    }

    private func actionNames(of button: UIButton) -> [String] {
        button.actions(forTarget: target, forControlEvent: .touchUpInside) ?? []
    }

    private func buttonTitles(in view: UIView) -> [String] {
        if let button = view as? UIButton { return [button.title(for: .normal) ?? ""] }
        guard let stack = view as? UIStackView else { return [] }
        return stack.arrangedSubviews.flatMap(buttonTitles)
    }

    private func buttonsByTitle(in view: UIView) -> [String: UIButton] {
        var result: [String: UIButton] = [:]
        if let button = view as? UIButton, let title = button.title(for: .normal), !title.isEmpty {
            result[title] = button
        }
        for subview in view.subviews {
            result.merge(buttonsByTitle(in: subview)) { current, _ in current }
        }
        return result
    }

    private func actionNames(on button: UIButton) -> [String] {
        button.actions(forTarget: target, forControlEvent: .touchUpInside) ?? []
    }
}

private final class ActionTarget: NSObject {
    var literalInputs: [String] = []

    static let actions = KeyboardLayerActions(
        letter: #selector(letterTapped(_:)),
        literal: #selector(literalKeyTapped(_:)),
        backspace: #selector(backspaceTapped),
        space: #selector(spaceTapped),
        returnKey: #selector(returnTapped),
        togglePanel: #selector(togglePanelTapped),
        shift: #selector(shiftTapped),
        toggleEnglish: #selector(toggleEnglishTapped),
        numeric: #selector(numericTapped),
        symbols: #selector(symbolsTapped),
        abc: #selector(abcTapped),
        emoji: #selector(emojiTapped)
    )

    @objc func letterTapped(_ sender: UIButton) {}
    @objc func literalKeyTapped(_ sender: UIButton) {
        literalInputs.append(sender.title(for: .normal) ?? "")
    }
    @objc func backspaceTapped() {}
    @objc func spaceTapped() {}
    @objc func returnTapped() {}
    @objc func togglePanelTapped() {}
    @objc func shiftTapped() {}
    @objc func toggleEnglishTapped() {}
    @objc func numericTapped() {}
    @objc func symbolsTapped() {}
    @objc func abcTapped() {}
    @objc func emojiTapped() {}
}
