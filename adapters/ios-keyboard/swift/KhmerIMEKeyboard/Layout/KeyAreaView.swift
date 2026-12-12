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

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if hit == nil || hit is GlassKeyButton || hit?.superview is GlassKeyButton { return hit }
        // The touch fell between keys: hand it to the nearest one.
        return nearestKey(to: point) ?? hit
    }

    /// The visible key closest to `point` (in this view's coordinates).
    func nearestKey(to point: CGPoint) -> GlassKeyButton? {
        let keys = allDescendants(ofType: GlassKeyButton.self).filter { isShown($0) }
        let frames = keys.map { $0.convert($0.bounds, to: self) }
        return KeyHitRouting.nearestIndex(to: point, in: frames).map { keys[$0] }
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
