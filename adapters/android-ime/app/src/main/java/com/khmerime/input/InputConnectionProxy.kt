package com.khmerime.input

import android.view.KeyEvent
import android.view.inputmethod.ExtractedText
import android.view.inputmethod.ExtractedTextRequest
import android.view.inputmethod.InputConnection

// InputConnectionProxy
// ====================
// Wraps a live InputConnection so KhmerInputHandler can insert and delete text
// without knowing about the Android framework. Implements the same TextProxy
// interface used by InMemoryTextProxy in tests.

class InputConnectionProxy(
    private val ic: InputConnection,
    // The field's extracted text, or null when it hides it. A seam for JVM tests, where the
    // android.jar stubs cannot build an ExtractedTextRequest.
    private val extractedText: (InputConnection) -> ExtractedText? = { it.getExtractedText(ExtractedTextRequest(), 0) },
    // Sends one key press (down + up). A seam for JVM tests, where the stubs cannot build a KeyEvent.
    private val pressKey: (InputConnection, Int) -> Unit = { conn, key ->
        conn.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, key))
        conn.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, key))
    },
) : TextProxy {

    override fun insertText(text: String) {
        ic.commitText(text, 1)
    }

    override fun deleteBackward() {
        ic.deleteSurroundingText(1, 0)
    }

    // One IPC deletes the whole roman buffer instead of one call per char.
    override fun deleteBackward(count: Int) {
        if (count > 0) ic.deleteSurroundingText(count, 0)
    }

    // One IPC removes the roman on both sides of the caret.
    override fun deleteAround(before: Int, after: Int) {
        if (before > 0 || after > 0) ic.deleteSurroundingText(before, after)
    }

    override val textBeforeCursor: String?
        get() = ic.getTextBeforeCursor(256, 0)?.toString()

    override val textAfterCursor: String?
        get() = ic.getTextAfterCursor(256, 0)?.toString()

    // Roman letters are one unit each, so a field without extracted text gets one DPAD key per unit.
    override fun moveCaret(offset: Int) = moveCaret(offset, arrowPresses = kotlin.math.abs(offset))

    // A field without extracted text moves one cluster per DPAD key, so one key does it.
    override fun moveCaretOneCluster(offset: Int) = moveCaret(offset, arrowPresses = 1)

    // Absolute caret from the field's extracted text, then setSelection. A field that hides its
    // extracted text or its selection gets `arrowPresses` DPAD keys instead; the field then moves
    // by its own cluster rule.
    private fun moveCaret(offset: Int, arrowPresses: Int) {
        val extracted = extractedText(ic)
        val caret = extracted?.takeIf { it.selectionStart >= 0 }?.let {
            KhmerCaretStep.caretAfter(it.startOffset + it.selectionStart, it.startOffset + it.selectionEnd, offset)
        }
        if (caret != null) {
            ic.setSelection(caret, caret)
            return
        }
        val key = if (offset < 0) KeyEvent.KEYCODE_DPAD_LEFT else KeyEvent.KEYCODE_DPAD_RIGHT
        repeat(arrowPresses) { pressKey(ic, key) }
    }

    // Non-null only when a non-empty selection exists. getSelectedText returns the
    // selected span (or null/empty when the cursor is collapsed).
    override val selectedText: String?
        get() = ic.getSelectedText(0)?.toString()?.takeIf { it.isNotEmpty() }

    // Replace the selection with nothing. commitText("") over a selection deletes
    // it in one IPC — deleteSurroundingText(1,0) would not touch the selection.
    override fun deleteSelection() {
        ic.commitText("", 1)
    }

    override fun performEditorAction(actionId: Int): Boolean = ic.performEditorAction(actionId)

    override fun sendEnterKey() {
        ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_ENTER))
        ic.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_ENTER))
    }
}
