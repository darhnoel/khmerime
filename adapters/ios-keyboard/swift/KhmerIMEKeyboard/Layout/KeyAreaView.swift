import UIKit

// KeyHitRouting / KeyAreaView
// ===========================
// Every point of the key area belongs to its nearest key, so taps in the gaps
// between keys, between rows and in the margins beside the A–L row type the
// nearest key instead of doing nothing (they were 17% of the key area on an
// iPhone SE). Keys look the same and a tap on a key still types that key.
// Pure geometry: the distance from the tap to each key's frame. No prediction.

enum KeyHitRouting {
    /// Index of the frame closest to `point` (0 when inside it), or nil if there are none.
    static func nearestIndex(to point: CGPoint, in frames: [CGRect]) -> Int? {
        var best: (distance: CGFloat, index: Int)?
        for (index, frame) in frames.enumerated() {
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            let distance = dx * dx + dy * dy
            if best == nil || distance < best!.distance { best = (distance, index) }
        }
        return best?.index
    }
}

/// The container of one key layer (QWERTY, 123, #+=).
final class KeyAreaView: UIView {

    // A word is being typed in Khmer mode: the ✦ key rests (dimmed) and its area types A and Z,
    // and EN, 123 and ☺ rest (dimmed and disabled, so a tap does nothing) on every layer. 123 and
    // ☺ sit under Z, X and C, so a slip there would otherwise switch the layer mid-word.
    private var smartKeyComposing = false
    private var smartKeyState: KeyboardState = .qwerty

    func setSmartKey(composing: Bool, state: KeyboardState) {
        smartKeyComposing = composing
        smartKeyState = state
        smartKey?.isResting = composing && state == .qwerty
        for key in restingKeys {
            key.isResting = composing
            key.isEnabled = !composing
        }
    }

    private var restingKeys: [GlassKeyButton] {
        allDescendants(ofType: GlassKeyButton.self).filter {
            ["EN", "123"].contains($0.title(for: .normal)) || $0.tag == KeyboardLayerFactory.emojiKeyTag
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if let key = (hit as? GlassKeyButton) ?? (hit?.superview as? GlassKeyButton) {
            let routed = smartKeyRouted(key, at: point)
            return routed === key ? hit : routed
        }
        if hit == nil { return hit }
        // The touch fell between keys: hand it to the nearest one.
        return nearestKey(to: point) ?? hit
    }

    /// The visible key closest to `point` (in this view's coordinates).
    func nearestKey(to point: CGPoint) -> GlassKeyButton? {
        let keys = allDescendants(ofType: GlassKeyButton.self).filter { isShown($0) }
        let frames = keys.map { $0.convert($0.bounds, to: self) }
        guard let nearest = KeyHitRouting.nearestIndex(to: point, in: frames).map({ keys[$0] }) else { return nil }
        return smartKeyRouted(nearest, at: point)
    }

    private var smartKey: GlassKeyButton? {
        allDescendants(tag: SmartKeyTags.shiftSlot)
            .compactMap { $0 as? GlassKeyButton }
            .first { $0.title(for: .normal) == "✦" }
    }

    // While a word is typed the ✦ key's area belongs to A (top half) or Z (bottom half).
    private func smartKeyRouted(_ key: GlassKeyButton, at point: CGPoint) -> GlassKeyButton {
        guard smartKeyComposing, key === smartKey else { return key }
        let frame = key.convert(key.bounds, to: self)
        let target = SmartKeyTouchRule.target(
            composing: smartKeyComposing, keyboardState: smartKeyState, point: point, in: frame
        )
        guard case .letter(let letter) = target else { return key }
        return allDescendants(tag: SmartKeyTags.letter)
            .compactMap { $0 as? GlassKeyButton }
            .first { isShown($0) && $0.title(for: .normal)?.lowercased() == letter } ?? key
    }

    private func isShown(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let v = current, v !== self {
            if v.isHidden || v.alpha < 0.01 || !v.isUserInteractionEnabled { return false }
            current = v.superview
        }
        return true
    }
}
