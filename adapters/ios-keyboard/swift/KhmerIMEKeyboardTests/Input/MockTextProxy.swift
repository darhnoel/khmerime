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

    // Setting `text` from a test is a change made by the app; a caret past the new end goes to the end.
    var text = "" {
        didSet { if let caret = caretUTF16, caret > text.utf16.count { caretUTF16 = nil } }
    }
    var autoSpaceAfterInsert = false
    // False stands for a password or one-time-code field.
    var allowsLearning = true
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
    // queues the move and the context shows it once applyNextCaretMove() runs. The app applies
    // the keyboard's edits in order, so an insert or delete sent after a queued move waits
    // behind it.
    var appliesCaretMovesOneAtATime = false
    private enum Op { case move(Int), insert(String), delete }
    private var queuedOps: [Op] = []

    // Applies the queued edits up to and including the next caret move.
    func applyNextCaretMove() {
        while !queuedOps.isEmpty {
            let op = queuedOps.removeFirst()
            apply(op)
            if case .move = op { return }
        }
    }

    // Applies everything still queued.
    func applyPendingEdits() {
        while !queuedOps.isEmpty { apply(queuedOps.removeFirst()) }
    }

    private func apply(_ op: Op) {
        switch op {
        case .move(let offset): placeCaret(atUTF16: (caretUTF16 ?? text.utf16.count) + offset)
        case .insert(let s): applyInsert(s)
        case .delete: applyDelete()
        }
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
        if !queuedOps.isEmpty { queuedOps.append(.insert(s)); return }
        applyInsert(s)
    }

    private func applyInsert(_ s: String) {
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
        if !queuedOps.isEmpty { queuedOps.append(.delete); return }
        applyDelete()
    }

    private func applyDelete() {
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
            queuedOps.append(.move(offset))
            return
        }
        if contextLags && contextBeforeCaretMove == nil {
            contextBeforeCaretMove = (documentContextBeforeInput ?? "", documentContextAfterInput ?? "")
        }
        placeCaret(atUTF16: (caretUTF16 ?? text.utf16.count) + offset)
    }
}
