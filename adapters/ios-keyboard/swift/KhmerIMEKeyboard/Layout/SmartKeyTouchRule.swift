import UIKit

// Tags of the keys the rule reads: the Khmer letters, and the ✦ slot (Shift in English mode).
enum SmartKeyTags {
    static let letter = 996
    static let shiftSlot = 997
    // ☺. Here (not only on KeyboardLayerFactory) because the app compiles KeyAreaView without
    // the layer factory.
    static let emoji = 994
}

// Where a touch on the ✦ key goes.
enum SmartKeyTarget: Equatable {
    case smartKey
    case letter(String)
}

// While a word is typed in Khmer mode the ✦ key rests: it never fires, its top half types A and
// its bottom half (and the gap between ✦ and Z) types Z. Idle, CharPick (✦ is the way out),
// English (the key is Shift) and the number layers keep every key's touch area as it is.
enum SmartKeyTouchRule {
    /// `point` and `frame` share one coordinate space; the point may lie beside the key (the gap).
    static func target(
        composing: Bool,
        keyboardState: KeyboardState,
        point: CGPoint,
        in frame: CGRect
    ) -> SmartKeyTarget {
        guard composing, keyboardState == .qwerty else { return .smartKey }
        if point.x > frame.maxX { return .letter("z") }
        return point.y < frame.midY ? .letter("a") : .letter("z")
    }
}
