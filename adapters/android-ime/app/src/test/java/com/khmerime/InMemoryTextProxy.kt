package com.khmerime

import com.khmerime.input.TextProxy

class InMemoryTextProxy : TextProxy {

    private val buffer = StringBuilder()

    val text: String get() = buffer.toString()

    // Ordered log of the edit operations the handler performed, so tests can assert not just the
    // final text but the sequence — e.g. that a standalone digit inserts its Khmer form once
    // rather than inserting the raw key and then deleting/reinserting it (the "123" flicker).
    val ops = mutableListOf<String>()

    // Records the last Editor Action the handler performed (null if none yet).
    var lastEditorAction: Int? = null
        private set

    // Counts real Enter key events the handler sent (for single-line no-action fields).
    var enterKeyCount: Int = 0
        private set

    // Caret as a UTF-16 index into the text; edits happen here. Follows the end of the text
    // until moveCaret moves it.
    var caret: Int = 0
        private set

    override val textBeforeCursor: String get() = buffer.substring(0, caret)

    override val textAfterCursor: String get() = buffer.substring(caret)

    override fun moveCaret(offset: Int) {
        ops.add("moveCaret($offset)")
        caret = (caret + offset).coerceIn(0, buffer.length)
    }

    // Test-only selection model: setSelection(s) marks `s` as the trailing
    // selected region of the field; deleteSelection() removes it.
    private var selection: String? = null
    fun setSelection(text: String) { selection = text }

    override val selectedText: String? get() = selection

    override fun deleteSelection() {
        val s = selection ?: return
        val at = buffer.lastIndexOf(s)
        if (at >= 0) {
            buffer.delete(at, at + s.length)
            caret = at
        }
        selection = null
    }

    override fun insertText(text: String) {
        ops.add("insert($text)")
        // Inserting over a selection replaces it (real IME behavior).
        deleteSelection()
        buffer.insert(caret, text)
        caret += text.length
    }

    override fun deleteBackward() {
        ops.add("delBack")
        deleteBeforeCaret(1)
    }

    override fun deleteBackward(count: Int) {
        ops.add("delBack($count)")
        deleteBeforeCaret(count)
    }

    override fun deleteAround(before: Int, after: Int) {
        ops.add("delAround($before,$after)")
        buffer.delete(caret, (caret + after).coerceAtMost(buffer.length))
        deleteBeforeCaret(before)
    }

    private fun deleteBeforeCaret(count: Int) {
        val from = (caret - count).coerceAtLeast(0)
        buffer.delete(from, caret)
        caret = from
    }

    // Test-only: simulate the host clearing the field outside the keyboard
    // (search-box ✖, select-all + delete). The keyboard is not told via a key.
    fun clearExternally() {
        buffer.setLength(0)
        caret = 0
        selection = null
    }

    override fun performEditorAction(actionId: Int): Boolean {
        lastEditorAction = actionId
        return true
    }

    override fun sendEnterKey() {
        enterKeyCount++
    }
}
