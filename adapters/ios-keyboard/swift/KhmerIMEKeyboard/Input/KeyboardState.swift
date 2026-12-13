// KeyboardState
// =============
// The five mutually exclusive visual/input states the keyboard can be in.
// Kept in its own file so KeyboardInputHandler (no UIKit) and
// KeyboardViewController (UIKit) can both import it.
//
// Transitions:
//   qwerty ⇄ numeric ⇄ symbols     (123 / #+= / ABC layer keys)
//   qwerty → charPick               (✦ key or strip long-press)
//   charPick → qwerty               (✦ dismiss, or ⌫ from alphabet)
//   qwerty → spell                  (✎ in the preedit strip, while composing)
//   spell → qwerty                  (Save, ✕, or the field / keyboard going away)

enum KeyboardState {
    case qwerty
    case numeric
    case symbols
    case charPick
    // Spelling a personal word: the spelling strip and keys replace the strip, the candidate
    // row and the key layers.
    case spell
}
