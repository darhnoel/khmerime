package com.khmerime.input

// TextProxy
// =========
// Abstracts text-field operations so KhmerInputHandler can be unit-tested
// without a real InputConnection. Mirrors iOS TextProxy.

interface TextProxy {
    fun insertText(text: String)
    fun deleteBackward()

    // Delete `count` chars before the cursor in a single operation. Replacing a
    // roman buffer with committed Khmer would otherwise fire one IPC per char;
    // batching is one cross-process call. Default keeps existing callers working.
    fun deleteBackward(count: Int) {
        repeat(count) { deleteBackward() }
    }

    // Delete `before` chars before the caret and `after` chars after it. A commit with the caret
    // inside the roman removes the roman on both sides of it.
    fun deleteAround(before: Int, after: Int) {
        moveCaret(after)
        deleteBackward(before + after)
    }

    val textBeforeCursor: String?

    // Text after the caret, or null for proxies that cannot read it. The space-bar slide
    // needs it to step the caret right.
    val textAfterCursor: String? get() = null

    // Move the caret `offset` UTF-16 units (negative = left). Default no-op.
    fun moveCaret(offset: Int) {}

    // Move the caret over one grapheme cluster that is `offset` UTF-16 units long (negative =
    // left). A proxy that steps by the field's own cluster rule moves one cluster.
    fun moveCaretOneCluster(offset: Int) = moveCaret(offset)

    // Non-null when the host field has a non-empty selection. Backspace (and any
    // char insert) must replace the whole selection, not delete a single char —
    // deleteSurroundingText(1,0) does not touch a selection. Default null keeps
    // proxies that don't model selection (tests, simple fields) behaving as before.
    val selectedText: String? get() = null

    // Replace the current selection with nothing (bulk-delete selected text).
    // Default no-op for proxies without selection support.
    fun deleteSelection() {}

    // Performs the host field's Editor Action (Search / Go / Send / …) instead of
    // inserting text. Returns whether the field consumed it. See CONTEXT.md
    // "Editor Action".
    fun performEditorAction(actionId: Int): Boolean

    // Sends a real KEYCODE_ENTER key event (down + up). Used for single-line
    // fields with no declared Editor Action, which submit on the Enter key
    // rather than on a committed newline. See CONTEXT.md "Editor Action".
    fun sendEnterKey()
}
