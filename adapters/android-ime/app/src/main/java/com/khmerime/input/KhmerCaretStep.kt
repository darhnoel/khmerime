package com.khmerime.input

import java.text.BreakIterator

// KhmerCaretStep
// ==============
// How far one slide step moves the app's text caret: one grapheme cluster, so the caret never
// lands inside an emoji or a combining sequence. The platform break iterator also splits a
// Khmer consonant from its coeng subscript (ខ្ញុំ comes out as ខ្ + ញុំ), so a cluster that ends
// in COENG joins the cluster after it. Lengths are UTF-16 units, 0 at the edge.

object KhmerCaretStep {
    private const val COENG = '្'

    // Length of the cluster just before the caret; `before` is the text before it.
    fun left(before: String): Int {
        if (before.isEmpty()) return 0
        val iterator = BreakIterator.getCharacterInstance().apply { setText(before) }
        var start = iterator.preceding(before.length)
        // The cluster ahead of `start` ends in COENG: it belongs with the one just taken.
        while (start > 0 && before[start - 1] == COENG) start = iterator.preceding(start)
        return before.length - start
    }

    // Length of the cluster just after the caret; `after` is the text after it.
    fun right(after: String): Int {
        if (after.isEmpty()) return 0
        val iterator = BreakIterator.getCharacterInstance().apply { setText(after) }
        var end = iterator.next()
        while (end != BreakIterator.DONE && after[end - 1] == COENG) {
            val next = iterator.next()
            if (next == BreakIterator.DONE) break
            end = next
        }
        return end
    }

    // Where one step of `offset` puts the caret in a field whose selection runs from
    // `selectionStart` to `selectionEnd` (either order). A left step counts from the selection's
    // start and a right step from its end, matching the text `left` and `right` measured; the
    // selection collapses. Null when the field reports no selection (a negative start).
    fun caretAfter(selectionStart: Int, selectionEnd: Int, offset: Int): Int? {
        if (selectionStart < 0) return null
        val from = if (offset < 0) minOf(selectionStart, selectionEnd) else maxOf(selectionStart, selectionEnd)
        return (from + offset).coerceAtLeast(0)
    }
}
