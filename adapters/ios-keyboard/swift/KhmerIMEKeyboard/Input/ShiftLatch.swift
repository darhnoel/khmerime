import Foundation

// ShiftLatch
// ==========
// English-mode Shift. Same rules as the stock iOS keyboard:
//   tap            → once   (next letter uppercase, then back to off)
//   quick 2nd tap  → locked (caps lock until tapped again)
//   tap while on   → off
// Time is passed in so the rules stay testable without a clock.
// Android equivalent: com.khmerime.input.ShiftLatch.

enum ShiftState: Equatable {
    case off
    case once
    case locked
}

final class ShiftLatch {
    static let doubleTapInterval: TimeInterval = 0.35

    private(set) var state: ShiftState = .off

    // Time of the tap that turned Shift on; a second tap within doubleTapInterval locks.
    private var onSince: TimeInterval?

    func tap(now: TimeInterval) {
        switch state {
        case .off:
            onSince = now
            state = .once
        case .once:
            let since = onSince
            onSince = nil
            if let since, now - since <= Self.doubleTapInterval {
                state = .locked
            } else {
                state = .off
            }
        case .locked:
            onSince = nil
            state = .off
        }
    }

    func letterTyped() {
        if state == .once { reset() }
    }

    func reset() {
        state = .off
        onSince = nil
    }

    func apply(_ letter: String) -> String {
        state == .off ? letter : letter.uppercased()
    }
}
