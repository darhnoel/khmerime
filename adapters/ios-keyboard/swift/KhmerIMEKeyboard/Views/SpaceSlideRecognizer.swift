import UIKit
import UIKit.UIGestureRecognizerSubclass

// SpaceSlideRecognizer
// ====================
// A one-finger recognizer that stays `.possible` until the finger has travelled more than
// `deadZone` horizontally from where it landed, then begins. Up/down motion is ignored. A
// touch that ends before that fails, so the key under it still gets its tap; once it begins,
// `cancelsTouchesInView` cancels the key's touches and the release never taps.
// `dx` is the finger's horizontal travel from where it landed, in window points.

final class SpaceSlideRecognizer: UIGestureRecognizer {
    private let deadZone: CGFloat
    private var touch: UITouch?
    private var downX: CGFloat = 0
    private(set) var dx: CGFloat = 0

    init(deadZone: CGFloat) {
        self.deadZone = deadZone
        super.init(target: nil, action: nil)
        cancelsTouchesInView = true
    }

    // Whether a horizontal travel of `dx` has left the dead zone.
    static func shouldBegin(dx: CGFloat, deadZone: CGFloat) -> Bool {
        abs(dx) > deadZone
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touch == nil, let first = touches.first else { return }
        touch = first
        downX = first.location(in: nil).x
        dx = 0
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        dx = touch.location(in: nil).x - downX
        switch state {
        case .possible:
            if Self.shouldBegin(dx: dx, deadZone: deadZone) { state = .began }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        state = (state == .began || state == .changed) ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        state = (state == .began || state == .changed) ? .cancelled : .failed
    }

    override func reset() {
        touch = nil
        dx = 0
    }
}
