package com.khmerime.input

// EmojiSearchBuffer
// =================
// The emoji search field's text: a one-line, in-memory TextProxy the input handler types into
// while the person searches (see RoutingTextProxy). `onChange` fires after every edit and caret
// move, so the field and its results can redraw.
class EmojiSearchBuffer : TextProxy {

    private val buffer = StringBuilder()

    val text: String get() = buffer.toString()

    // The caret as a UTF-16 index into the text.
    var caret: Int = 0
        private set

    var onChange: (() -> Unit)? = null

    override val textBeforeCursor: String get() = buffer.substring(0, caret)

    override val textAfterCursor: String get() = buffer.substring(caret)

    override fun insertText(text: String) {
        // One line: a newline (Enter in a field without an action) is dropped.
        val line = text.filter { it != '\n' && it != '\r' }
        if (line.isEmpty()) return
        buffer.insert(caret, line)
        caret += line.length
        changed()
    }

    override fun deleteBackward() = deleteBackward(1)

    override fun deleteBackward(count: Int) {
        val from = (caret - count).coerceAtLeast(0)
        if (from == caret) return
        buffer.delete(from, caret)
        caret = from
        changed()
    }

    override fun deleteAround(before: Int, after: Int) {
        buffer.delete(caret, (caret + after).coerceAtMost(buffer.length))
        val from = (caret - before).coerceAtLeast(0)
        buffer.delete(from, caret)
        caret = from
        changed()
    }

    override fun moveCaret(offset: Int) {
        caret = (caret + offset).coerceIn(0, buffer.length)
        changed()
    }

    fun clear() {
        buffer.setLength(0)
        caret = 0
        changed()
    }

    // The search field has no Editor Action and no Enter key.
    override fun performEditorAction(actionId: Int): Boolean = false

    override fun sendEnterKey() {}

    private fun changed() {
        onChange?.invoke()
    }
}
