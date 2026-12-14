import UIKit

// ChipPressFeedback
// =================
// What a touch on a next-word chip or an idle tool segment does: the input click, a light haptic
// and a quick fade to `pressedAlpha`, then a slower fade back. Both views call this, so the two
// always give the same feedback.
enum ChipPressFeedback {
    static let pressedAlpha: CGFloat = 0.65
    private static let haptic = UIImpactFeedbackGenerator(style: .light)

    static func began(_ view: UIView) {
        UIDevice.current.playInputClick()
        haptic.impactOccurred(intensity: 0.5)
        haptic.prepare()
        UIView.animate(withDuration: 0.08) { view.alpha = pressedAlpha }
    }

    static func ended(_ view: UIView) {
        UIView.animate(withDuration: 0.22) { view.alpha = 1 }
    }
}
