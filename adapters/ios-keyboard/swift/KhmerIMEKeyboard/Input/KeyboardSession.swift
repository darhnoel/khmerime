import Foundation

// KeyboardSession
// ===============
// Wraps the UniFFI-generated KhmerImeSession and documents the render-loop
// contract that every platform adapter must follow.
//
// Android equivalent
// ------------------
// Create an identical wrapper in Kotlin around the UniFFI KhmerImeSession.
// The method names, initialisation parameters, and render-loop invariants
// are the same. Only the view layer (UIKit vs Android Views) differs.
//
//   class KeyboardSession(context: Context) {
//       private val inner = KhmerImeSession()
//       fun sendCharacter(ch: String): IosRenderState = inner.processCharacter(ch)
//       fun sendBackspace(): IosRenderState = inner.processBackspace()
//       // … same pattern for all methods
//   }
//
// Render-loop invariant
// ---------------------
// Every key tap — letter, digit, symbol, backspace, space, return — MUST go
// through the session. Never insert text into the host text field without
// consulting the session first.
//
// The session owns romanisation + segmentation + candidate ranking.
// The UI only reads IosRenderState and updates views accordingly.
//
// Roman-buffer pattern
// --------------------
// iOS (and Android) speculatively insert the roman char into the host text
// field as the user types. On ⏎ the roman chars are bulk-deleted and replaced
// with the committed Khmer text. `romanBuffer` in KeyboardViewController
// (or its Android equivalent) tracks exactly what has been inserted so the
// controller knows how many deleteBackward() / deleteSurroundingText() calls
// to make.
//
// Session lifecycle
// -----------------
// Create once in viewDidLoad / onCreateInputView.
// Call focusIn() when the keyboard becomes visible.
// Call focusOut() when it disappears.

final class KeyboardSession {

    private let inner: KhmerImeSession

    init() {
        inner = KhmerImeSession()
    }

    // MARK: - Lifecycle

    func focusIn()  -> IosRenderState { inner.focusIn() }
    func focusOut() -> IosRenderState { inner.focusOut() }

    // Smart-mode model refinement is optional. Without a registered provider,
    // the core returns the standard result unchanged.
    func isModelMode() -> Bool { inner.isModelMode() }
    // Standard/Smart toggle. Rebuilds the session; Smart attaches the Model-mode visible refiner.
    // Inert without a registered provider (the flag flips regardless). Never panics.
    func setModelMode(_ enabled: Bool) { inner.setModelMode(enabled: enabled) }
    func refineWithModel(expectedRaw: String) -> IosRenderState { inner.refineWithModel(expectedRaw: expectedRaw) }

    // MARK: - Personal words

    // Replaces the saved personal words (oldest first). They rank first and arrive flagged
    // (IosRenderState.candidatePersonal, IosPhraseCandidate.personal) so the UI can show a star.
    // setModelMode keeps them.
    func setPersonalWords(_ words: [IosPersonalWord]) -> IosRenderState {
        inner.setPersonalWords(words: words)
    }

    // The word the spelling screen opens on, or nil when nothing is composing.
    func spellTarget() -> IosSpellTarget? { inner.spellTarget() }

    // Applies a spelled word (call setPersonalWords with it included first). A whole-composition
    // target commits it (commitText); a segment target selects it and keeps composing.
    func finishSpell(_ target: IosSpellTarget, khmer: String) -> IosRenderState {
        inner.finishSpell(target: target, khmer: khmer)
    }

    // MARK: - Next-word row and learned words

    // Replaces the learned history and pairs from the learned-words file body (LearnedWordsStore).
    // setModelMode keeps them.
    func setLearnedWords(_ tsv: String) { inner.setLearnedWords(tsv: tsv) }

    // The learned words as the file body, for LearnedWordsStore.save.
    func learnedWordsTsv() -> String { inner.learnedWordsTsv() }

    // True once after the learned words changed since the last call: the keyboard saves then.
    func takeLearnedChanged() -> Bool { inner.takeLearnedChanged() }

    // Learning is off in password and other private fields.
    func setLearningEnabled(_ enabled: Bool) { inner.setLearningEnabled(enabled: enabled) }
    func learningEnabled() -> Bool { inner.learningEnabled() }

    // The next-word row for the stored context.
    func nextWordRow() -> IosNextWordRow { inner.nextWordRow() }

    // Resolves the context from the text before the caret, stores it, and returns its row.
    func nextWordRow(forText textBeforeCaret: String) -> IosNextWordRow {
        inner.nextWordRowForText(textBeforeCaret: textBeforeCaret)
    }

    // The person tapped `word` in the row: learns it, makes it the context, returns the row after it.
    func acceptPrediction(_ word: String) -> IosNextWordRow { inner.acceptPrediction(word: word) }

    // Removes the learned pair from the stored context to `word`; nil for a built-in word.
    func forgetLearned(_ word: String) -> IosForgottenPair? { inner.forgetLearned(word: word) }

    // Puts back a pair removed by forgetLearned (Undo).
    func restoreLearned(_ pair: IosForgottenPair) { inner.restoreLearned(pair: pair) }

    // Forgets every learned word and pair.
    func clearLearned() { inner.clearLearned() }

    // MARK: - Key routing

    func sendCharacter(_ ch: String) -> IosRenderState { inner.processCharacter(ch: ch) }
    func sendBackspace()             -> IosRenderState { inner.processBackspace() }
    // Moves the roman cursor by `delta` chars, clamped to the roman; its reply carries
    // roman_cursor (nil at the end).
    func moveRomanCursor(_ delta: Int) -> IosRenderState { inner.moveRomanCursor(delta: Int32(delta)) }
    func sendSpace()                 -> IosRenderState { inner.processSpace() }
    func sendReturn()                -> IosRenderState { inner.processEnter() }

    // Toggles Segment Edit Mode on the focused segment (Tab key / 0xFF09).
    // First call: enters edit mode — next printable replaces the segment's roman input.
    // Second call: exits edit mode and pins the segment.
    func sendTab() -> IosRenderState { inner.processTab() }

    // Focuses segment `index` without entering edit mode: the first-tap primitive.
    // Arrows only move focus inside edit mode, so taps must not use sendLeft/sendRight.
    func focusSegment(at index: Int) -> IosRenderState {
        inner.focusSegment(index: UInt32(index))
    }

    // Moves segment focus one step left / right within Segment Edit Mode.
    func sendLeft()  -> IosRenderState { inner.processLeft() }
    func sendRight() -> IosRenderState { inner.processRight() }

    // Selects the candidate at `index` (0-based) for the focused segment.
    // The session maps: index 0 → digit key '1', index 1 → '2', … index 8 → '9'.
    // Indices ≥ 9 are not reachable via digit keys; the caller must guard.
    func selectCandidate(at index: Int) -> IosRenderState {
        guard index < 9 else { return inner.focusIn() }
        return inner.processDigit(n: UInt8(index + 1))
    }

    // Selects Phrase Candidate `index` from the wheel (ADR-0014) as the active
    // Segmented Session, so a following Space/Enter commits it.
    func selectPhrase(at index: Int) -> IosRenderState {
        inner.selectPhrase(index: UInt64(index))
    }

    // MARK: - CharPick mode

    // Enters CharPick mode. Clears any active composition.
    // Returns a clean render state with empty candidates (no roman letter typed yet).
    func enterCharPick() -> IosRenderState { inner.enterCharPick() }

    // Exits CharPick mode and returns to Roman mode.
    func exitCharPick() -> IosRenderState { inner.exitCharPick() }
}
