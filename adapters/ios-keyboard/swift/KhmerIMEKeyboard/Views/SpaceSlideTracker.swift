import UIKit

// SpaceSlideTracker
// =================
// Turns a finger's horizontal motion on the space key into cursor steps.
//
// A touch is a tap until it travels more than `deadZone` from where it landed. From then on it
// is a slide: every `step` of travel from the point where the slide started is one step,
// positive to the right and negative to the left. Android twin: SpaceSlideTracker.kt.

struct SpaceSlideTracker {
    private let deadZone: CGFloat
    private let step: CGFloat
    private var downX: CGFloat = 0
    private var slideOriginX: CGFloat = 0
    private var stepsReported = 0

    private(set) var isSliding = false

    init(deadZone: CGFloat, step: CGFloat) {
        self.deadZone = deadZone
        self.step = step
    }

    mutating func down(x: CGFloat) {
        downX = x
        isSliding = false
        stepsReported = 0
    }

    // The signed number of steps gained since the previous call.
    mutating func move(x: CGFloat) -> Int {
        if !isSliding {
            guard abs(x - downX) > deadZone else { return 0 }
            isSliding = true
            slideOriginX = x
        }
        let total = Int((x - slideOriginX) / step)
        let gained = total - stepsReported
        stepsReported = total
        return gained
    }

    mutating func up() {
        isSliding = false
        stepsReported = 0
    }
}

// SpaceSlideGesture
// =================
// The pan on one space key. Its recognizer cancels the key's touches once it begins, so the
// release after a slide never fires the key's tap. The pan's translation feeds the tracker;
// each step goes to `onStep`, which returns whether the cursor moved (a step against an end
// returns false and gives no haptic tick). While sliding the key reads `◀ ▶`.
//
// The recognizer stays off while VoiceOver runs: the space key is tap-only then.

final class SpaceSlideGesture: NSObject {
    static let deadZone: CGFloat = 12
    static let step: CGFloat = 10
    static let slidingTitle = "◀ ▶"

    private var tracker = SpaceSlideTracker(deadZone: deadZone, step: step)
    private let recognizer = UIPanGestureRecognizer()
    private let haptic: UISelectionFeedbackGenerator
    private let onStep: (Int) -> Bool
    private weak var button: UIButton?
    private var titleBeforeSlide: String?

    init(button: UIButton, haptic: UISelectionFeedbackGenerator, onStep: @escaping (Int) -> Bool) {
        self.button = button
        self.haptic = haptic
        self.onStep = onStep
        super.init()
        recognizer.addTarget(self, action: #selector(panned(_:)))
        recognizer.cancelsTouchesInView = true
        setEnabled(!UIAccessibility.isVoiceOverRunning)
    }

    func setEnabled(_ enabled: Bool) {
        guard let button else { return }
        let installed = button.gestureRecognizers?.contains(recognizer) ?? false
        if enabled && !installed {
            button.addGestureRecognizer(recognizer)
        } else if !enabled && installed {
            button.removeGestureRecognizer(recognizer)
            tracker.up()
            restoreTitle()
        }
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            tracker.down(x: 0)
            feed(pan.translation(in: pan.view).x)
        case .changed:
            feed(pan.translation(in: pan.view).x)
        case .ended, .cancelled, .failed:
            tracker.up()
            restoreTitle()
        default:
            break
        }
    }

    private func feed(_ x: CGFloat) {
        let wasSliding = tracker.isSliding
        let steps = tracker.move(x: x)
        if !wasSliding && tracker.isSliding {
            titleBeforeSlide = button?.title(for: .normal)
            button?.setTitle(Self.slidingTitle, for: .normal)
            haptic.prepare()
        }
        guard steps != 0 else { return }
        let direction = steps > 0 ? 1 : -1
        for _ in 0..<abs(steps) {
            if onStep(direction) { haptic.selectionChanged() }
        }
    }

    private func restoreTitle() {
        guard let titleBeforeSlide else { return }
        button?.setTitle(titleBeforeSlide, for: .normal)
        self.titleBeforeSlide = nil
    }
}
