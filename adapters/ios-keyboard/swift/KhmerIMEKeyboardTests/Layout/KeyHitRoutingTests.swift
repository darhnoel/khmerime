import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// Taps in the gaps between keys, between rows and in the margins beside the
// A–L row used to do nothing (17% of the key area on an iPhone SE). Every
// point now belongs to its nearest key; taps on a key are unchanged.
final class KeyHitRoutingTests: XCTestCase {

    private let q = CGRect(x: 3, y: 8, width: 31.67, height: 45)
    private let w = CGRect(x: 40.67, y: 8, width: 31.33, height: 45)

    func test_pointOnAKey_isThatKey() {
        XCTAssertEqual(KeyHitRouting.nearestIndex(to: CGPoint(x: 20, y: 30), in: [q, w]), 0)
        XCTAssertEqual(KeyHitRouting.nearestIndex(to: CGPoint(x: 50, y: 30), in: [q, w]), 1)
    }

    func test_pointInAGap_goesToTheNearerKey() {
        XCTAssertEqual(KeyHitRouting.nearestIndex(to: CGPoint(x: 36, y: 30), in: [q, w]), 0)
        XCTAssertEqual(KeyHitRouting.nearestIndex(to: CGPoint(x: 39, y: 30), in: [q, w]), 1)
    }

    func test_noKeys_isNil() {
        XCTAssertNil(KeyHitRouting.nearestIndex(to: .zero, in: []))
    }
}

final class KeyAreaViewTests: XCTestCase {
    private var target: Target!
    private var layer: UIView!

    override func setUp() {
        super.setUp()
        target = Target()
        let factory = KeyboardLayerFactory(
            metrics: KeyboardLayoutMetrics(device: .phone), isIPad: false, target: target,
            globeKeyTag: 42, enKeyTag: 43, actions: Target.actions
        )
        // The iPhone SE key area.
        layer = factory.buildQwertyView()
        layer.frame = CGRect(x: 0, y: 0, width: 375, height: 216)
        layer.layoutIfNeeded()
    }

    private func key(at point: CGPoint) -> GlassKeyButton? {
        layer.hitTest(point, with: nil) as? GlassKeyButton
    }

    private func label(at point: CGPoint) -> String? {
        key(at: point)?.title(for: .normal)
    }

    func test_everyPointInTheKeyArea_landsOnAKey() {
        var dead: [CGPoint] = []
        for y in stride(from: 0.5, to: 216, by: 1) {
            for x in stride(from: 0.5, to: 375, by: 1) where key(at: CGPoint(x: x, y: y)) == nil {
                dead.append(CGPoint(x: x, y: y))
            }
        }
        XCTAssertTrue(dead.isEmpty, "\(dead.count) points still do nothing, e.g. \(dead.prefix(3))")
    }

    func test_tapsOnKeys_areUnchanged() {
        for button in layer.allDescendants(ofType: GlassKeyButton.self) where !button.isHidden {
            let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: layer)
            XCTAssertTrue(key(at: center) === button, "centre of \(button.title(for: .normal) ?? "icon")")
        }
    }

    func test_marginsBesideTheMiddleRow_typeAAndL() {
        XCTAssertEqual(label(at: CGPoint(x: 8, y: 83)), "A")
        XCTAssertEqual(label(at: CGPoint(x: 368, y: 83)), "L")
    }

    func test_gapBetweenRows_goesToTheNearerRow() {
        XCTAssertEqual(label(at: CGPoint(x: 195, y: 55)), "Y")
        XCTAssertEqual(label(at: CGPoint(x: 195, y: 59)), "G")
    }

    private var area: KeyAreaView { layer as! KeyAreaView }

    private func button(titled title: String) -> GlassKeyButton {
        layer.allDescendants(ofType: GlassKeyButton.self).first { $0.title(for: .normal) == title }!
    }

    private func smartKeyPoint(xFraction: CGFloat = 0.5, yFraction: CGFloat) -> CGPoint {
        let smart = button(titled: "✦")
        let frame = smart.convert(smart.bounds, to: layer)
        return CGPoint(x: frame.minX + frame.width * xFraction, y: frame.minY + frame.height * yFraction)
    }

    func test_whileComposing_topHalfOfSmartKey_typesA() {
        area.setSmartKey(composing: true, state: .qwerty)
        let point = smartKeyPoint(yFraction: 0.2)
        XCTAssertEqual(label(at: point), "A")
        let a = button(titled: "A")
        XCTAssertTrue(a.point(inside: layer.convert(point, to: a), with: nil), "touchUpInside must fire on A")
    }

    func test_whileComposing_bottomHalfOfSmartKey_typesZ() {
        area.setSmartKey(composing: true, state: .qwerty)
        let point = smartKeyPoint(yFraction: 0.8)
        XCTAssertEqual(label(at: point), "Z")
        let z = button(titled: "Z")
        XCTAssertTrue(z.point(inside: layer.convert(point, to: z), with: nil), "touchUpInside must fire on Z")
    }

    func test_whileComposing_gapBetweenSmartKeyAndZ_typesZ() {
        area.setSmartKey(composing: true, state: .qwerty)
        let smart = button(titled: "✦").convert(button(titled: "✦").bounds, to: layer)
        let z = button(titled: "Z").convert(button(titled: "Z").bounds, to: layer)
        XCTAssertEqual(label(at: CGPoint(x: (smart.maxX + z.minX) / 2, y: smart.minY + smart.height * 0.2)), "Z")
    }

    func test_whileComposing_smartKeyNeverFires() {
        area.setSmartKey(composing: true, state: .qwerty)
        for yFraction in stride(from: CGFloat(0.05), to: 1, by: 0.1) {
            XCTAssertNotEqual(label(at: smartKeyPoint(yFraction: yFraction)), "✦")
        }
    }

    func test_idle_smartKeyFiresAcrossItsWholeArea() {
        area.setSmartKey(composing: false, state: .qwerty)
        for yFraction in [CGFloat(0.1), 0.4, 0.6, 0.9] {
            XCTAssertEqual(label(at: smartKeyPoint(yFraction: yFraction)), "✦")
        }
    }

    func test_charPick_smartKeyStaysActive() {
        area.setSmartKey(composing: true, state: .charPick)
        for yFraction in [CGFloat(0.1), 0.4, 0.6, 0.9] {
            XCTAssertEqual(label(at: smartKeyPoint(yFraction: yFraction)), "✦")
        }
        XCTAssertFalse(button(titled: "✦").isResting)
    }

    func test_smartKeyDims_whenAWordStartsAndLightsWhenItEnds() {
        let smart = button(titled: "✦")
        XCTAssertFalse(smart.isResting)
        area.setSmartKey(composing: true, state: .qwerty)
        XCTAssertTrue(smart.isResting)
        area.setSmartKey(composing: false, state: .qwerty)
        XCTAssertFalse(smart.isResting)
    }

    // While a word is typed EN rests (dimmed) and cannot fire, like ✦; it lights when the word ends.
    func test_whileComposing_enKeyRestsAndCannotFire() {
        let en = button(titled: "EN")
        XCTAssertTrue(en.isEnabled)
        area.setSmartKey(composing: true, state: .qwerty)
        XCTAssertTrue(en.isResting)
        XCTAssertFalse(en.isEnabled, "a disabled control never sends touchUpInside")
        area.setSmartKey(composing: false, state: .qwerty)
        XCTAssertFalse(en.isResting)
        XCTAssertTrue(en.isEnabled)
    }

    func test_whileComposing_enKeyRestsOnTheNumberLayersToo() {
        let factory = KeyboardLayerFactory(
            metrics: KeyboardLayoutMetrics(device: .phone), isIPad: false, target: target,
            globeKeyTag: 42, enKeyTag: 43, actions: Target.actions
        )
        for layer in [factory.buildNumericView(), factory.buildSymbolsView()] {
            let en = layer.allDescendants(ofType: GlassKeyButton.self).first { $0.title(for: .normal) == "EN" }!
            (layer as! KeyAreaView).setSmartKey(composing: true, state: .qwerty)
            XCTAssertTrue(en.isResting)
            XCTAssertFalse(en.isEnabled)
        }
    }

    // While a word is typed 123 rests too, so a slip from Z or C cannot switch the layer mid-word.
    func test_whileComposing_numberKeyRestsAndCannotFire() {
        let numbers = button(titled: "123")
        XCTAssertTrue(numbers.isEnabled)
        area.setSmartKey(composing: true, state: .qwerty)
        XCTAssertTrue(numbers.isResting)
        XCTAssertFalse(numbers.isEnabled, "a disabled control never sends touchUpInside")
        area.setSmartKey(composing: false, state: .qwerty)
        XCTAssertFalse(numbers.isResting)
        XCTAssertTrue(numbers.isEnabled)
    }

    // ☺ sits next to 123, so it rests while a word is typed too.
    func test_whileComposing_emojiKeyRestsAndCannotFire() {
        let emoji = layer.allDescendants(ofType: GlassKeyButton.self).first { $0.tag == KeyboardLayerFactory.emojiKeyTag }!
        XCTAssertTrue(emoji.isEnabled)
        area.setSmartKey(composing: true, state: .qwerty)
        XCTAssertTrue(emoji.isResting)
        XCTAssertFalse(emoji.isEnabled, "a disabled control never sends touchUpInside")
        area.setSmartKey(composing: false, state: .qwerty)
        XCTAssertFalse(emoji.isResting)
        XCTAssertTrue(emoji.isEnabled)
    }

    // UIControl decides touchUpInside with the key's own point(inside:), so a key
    // that receives a gap touch must also accept it, or 123 / space / ⏎ would drop it.
    func test_routedKey_acceptsTheTouchItself() {
        let point = CGPoint(x: 238, y: 190)          // gap between space (ends 236) and EN (starts 242)
        guard let routed = key(at: point) else { return XCTFail("gap must route to a key") }
        XCTAssertEqual(routed.title(for: .normal), "space")
        XCTAssertTrue(routed.point(inside: layer.convert(point, to: routed), with: nil))
        let neighbour = layer.allDescendants(ofType: GlassKeyButton.self).first { $0.title(for: .normal) == "EN" }!
        XCTAssertFalse(neighbour.point(inside: layer.convert(point, to: neighbour), with: nil),
                       "only one key may claim a point")
    }
}

private final class Target: NSObject {
    static let actions = KeyboardLayerActions(
        letter: #selector(tapped(_:)), literal: #selector(tapped(_:)), backspace: #selector(plain),
        space: #selector(plain), returnKey: #selector(plain), togglePanel: #selector(plain),
        shift: #selector(plain), toggleEnglish: #selector(plain), numeric: #selector(plain),
        symbols: #selector(plain), abc: #selector(plain), emoji: #selector(plain)
    )
    @objc func tapped(_ sender: UIButton) {}
    @objc func plain() {}
}
