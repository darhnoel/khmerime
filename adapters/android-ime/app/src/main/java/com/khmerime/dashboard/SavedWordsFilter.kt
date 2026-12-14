package com.khmerime.dashboard

import com.khmerime.input.PersonalWord

// SavedWordsFilter
// ================
// What the saved-words list shows: the words newest first (the file keeps them oldest first),
// narrowed by the search text. The query matches the roman ignoring case, or the Khmer as a
// plain substring; each match carries the matched range so the row can colour it.
object SavedWordsFilter {

    // From this many words the search field (with the count) and the scroll thumb show.
    const val SEARCH_THRESHOLD = 30

    data class Match(val word: PersonalWord, val romanRange: IntRange?, val khmerRange: IntRange?)

    fun visible(words: List<PersonalWord>, query: String): List<Match> {
        val q = query.trim()
        val newestFirst = words.asReversed()
        if (q.isEmpty()) return newestFirst.map { Match(it, null, null) }
        return newestFirst.mapNotNull { word ->
            val roman = rangeOf(word.roman.indexOf(q, ignoreCase = true), q.length)
            val khmer = rangeOf(word.khmer.indexOf(q), q.length)
            if (roman == null && khmer == null) null else Match(word, roman, khmer)
        }
    }

    fun showsSearch(total: Int): Boolean = total >= SEARCH_THRESHOLD

    // The count inside the search field: "512", or "4 / 512" while searching.
    fun countLabel(shown: Int, total: Int, query: String): String =
        if (query.isBlank()) "$total" else "$shown / $total"

    // The message of the delete confirm box: the word as the row shows it, "មីលី · meyli".
    // Same text as the iOS SavedWordsFilter.deleteMessage.
    fun deleteMessage(word: PersonalWord): String = "${word.khmer} · ${word.roman}"

    // Done needs both halves of the pair, and a roman with at least one ASCII letter or digit:
    // the keyboard looks a word up by those alone (Rust normalize_pack_key), so a roman without
    // any could never match. Same rule as the iOS SavedWordsFilter.canSave.
    fun canSave(roman: String, khmer: String): Boolean =
        clean(roman).any { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' } && clean(khmer).isNotEmpty()

    // A field as it goes into the file: what was typed, minus every space. A saved word never
    // holds a space (Khmer has none between words, and the file uses tab and line breaks as
    // separators). Same rule as the iOS SavedWordsFilter.clean.
    fun clean(text: String): String = text.filterNot(::isSpace)

    // Space separators (U+0020, no-break, ideographic, …), line and paragraph separators, tab and
    // the other C0/C1 space controls, and the zero-width space. Zero-width joiner and non-joiner
    // shape Khmer and stay.
    fun isSpace(c: Char): Boolean = when (Character.getType(c)) {
        Character.SPACE_SEPARATOR.toInt(),
        Character.LINE_SEPARATOR.toInt(),
        Character.PARAGRAPH_SEPARATOR.toInt() -> true
        else -> c in '\u0009'..'\u000D' || c in '\u001C'..'\u001F' || c == '\u0085' || c == '\u200B'
    }

    private fun rangeOf(start: Int, length: Int): IntRange? =
        if (start < 0) null else start until start + length
}

// Geometry of the thin scroll thumb beside a long list: its height and top inside the track
// from the list's scroll extent/offset/range, and the row a drag fraction lands on.
object ScrollThumbMath {

    fun height(track: Float, extent: Int, range: Int, min: Float): Float {
        if (range <= 0) return track
        return (track * extent / range).coerceIn(minOf(min, track), track)
    }

    fun top(track: Float, thumb: Float, offset: Int, extent: Int, range: Int): Float {
        val scrollable = range - extent
        if (scrollable <= 0) return 0f
        return ((track - thumb) * offset / scrollable).coerceIn(0f, track - thumb)
    }

    fun positionAt(fraction: Float, count: Int): Int {
        if (count <= 0) return 0
        return Math.round(fraction.coerceIn(0f, 1f) * (count - 1))
    }
}
