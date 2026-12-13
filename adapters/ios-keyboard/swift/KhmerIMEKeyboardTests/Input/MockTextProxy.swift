@testable import KhmerIMEKeyboard

// MockTextProxy
// =============
// Simulates a text field as a plain String. Tests assert on `text` to
// verify exactly what the keyboard inserted and deleted.
//
// autoSpaceAfterInsert: set to true to simulate the iOS autocorrect behavior
// where insertText() after deleteBackward()×N appends a trailing space.
//
// The caret defaults to the end of `text`; insertText/deleteBackward act at it, and
// adjustTextPosition moves it. `caretUTF16` is nil while the caret sits at the end.

final class MockTextProxy: TextProxy {

    var text = ""
    var autoSpaceAfterInsert = false
    // Device behaviour: documentContextBeforeInput lags one edit behind the
    // keyboard's own insert/delete (it is fresh again by textDidChange()).
    var contextLags = false
    private var textBeforeLastEdit = ""
    private var pendingDeletes = 0
    // UTF-16 offset of the caret; nil = at the end of `text`.
    private(set) var caretUTF16: Int?
    // With contextLags, the context reported before the first caret move since the last edit
    // or settleContext() (the device catches up at textDidChange()).
    private var contextBeforeCaretMove: (before: String, after: String)?

    // A device applies each caret move asynchronously: with this on, adjustTextPosition only
    // queues the move and the context shows it once applyNextCaretMove() runs.
    var appliesCaretMovesOneAtATime = false
    private var queuedCaretMoves: [Int] = []

    func applyNextCaretMove() {
        guard !queuedCaretMoves.isEmpty else { return }
        placeCaret(atUTF16: (caretUTF16 ?? text.utf16.count) + queuedCaretMoves.removeFirst())
    }

    var textBeforeCaret: String { split().before }
    var textAfterCaret: String { split().after }

    // Puts the caret `offset` UTF-16 units from the start of `text`.
    func placeCaret(atUTF16 offset: Int) {
        caretUTF16 = offset >= text.utf16.count ? nil : max(offset, 0)
    }

    // The device's context has caught up with the caret (textDidChange() time).
    func settleContext() {
        contextBeforeCaretMove = nil
        textBeforeLastEdit = text
    }

    private func split() -> (before: String, after: String) {
        let offset = caretUTF16 ?? text.utf16.count
        let at = String.Index(utf16Offset: offset, in: text)
        return (String(text[..<at]), String(text[at...]))
    }

    func insertText(_ s: String) {
        textBeforeLastEdit = text
        contextBeforeCaretMove = nil
        // iOS only appends the autocorrect space for word replacements, not for
        // newlines, spaces, or other non-word inserts.
        let inserted = autoSpaceAfterInsert && pendingDeletes > 0 && !s.hasSuffix("\n") && s != " "
            ? s + " " : s
        let (before, after) = split()
        text = before + inserted + after
        if caretUTF16 != nil { caretUTF16 = before.utf16.count + inserted.utf16.count }
        pendingDeletes = 0
    }

    func deleteBackward() {
        var (before, after) = split()
        guard !before.isEmpty else { return }
        textBeforeLastEdit = text
        contextBeforeCaretMove = nil
        before.removeLast()
        text = before + after
        if caretUTF16 != nil { caretUTF16 = before.utf16.count }
        pendingDeletes += 1
    }

    var documentContextBeforeInput: String? {
        if let stale = contextBeforeCaretMove { return stale.before }
        return contextLags ? textBeforeLastEdit : textBeforeCaret
    }

    var documentContextAfterInput: String? {
        contextBeforeCaretMove?.after ?? textAfterCaret
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        if appliesCaretMovesOneAtATime {
            queuedCaretMoves.append(offset)
            return
        }
        if contextLags && contextBeforeCaretMove == nil {
            contextBeforeCaretMove = (documentContextBeforeInput ?? "", documentContextAfterInput ?? "")
        }
        placeCaret(atUTF16: (caretUTF16 ?? text.utf16.count) + offset)
    }
}
