package com.khmerime.emoji

import com.khmerime.input.KhmerInputHandler
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.RoutingTextProxy

// What the search field shows: its text and the caret's index into it.
// While a word is typed, `roman` is its roman, drawn small and grey after the Khmer.
data class EmojiSearchField(val text: String, val caret: Int, val roman: String? = null)

// EmojiSearchInput
// ================
// Typing the emoji search query with the keyboard's one input handler. Entering search points the
// handler's proxy at the search buffer and turns learning off; leaving commits the word being
// typed into the buffer, clears the query, then points back at the app and restores learning.
// Emoji always go to the app.
class EmojiSearchInput(
    private val handler: KhmerInputHandler,
    private val router: RoutingTextProxy,
    // Whether the app's field lets the keyboard learn (LearningPolicy), restored on leaving.
    private val learningAllowed: Boolean,
) {
    // Counts enters and leaves, so a leave whose commit lands after a new enter changes nothing.
    private var generation = 0

    val query: String get() = router.buffer.text

    val searching: Boolean get() = router.searching

    fun enter() {
        generation++
        router.buffer.clear()
        router.searching = true
        handler.setLearningEnabled(false)
    }

    fun leave() {
        if (!router.searching) return
        val leaving = ++generation
        handler.commitThen {
            if (leaving != generation) return@commitThen
            router.buffer.clear()
            router.searching = false
            handler.setLearningEnabled(learningAllowed)
            handler.refreshNextWordRow()
        }
    }

    // What row 2 searches for, given the handler's last rendered state. While a word is typed:
    // the committed query before it + each of its spellings (the composition's candidates, top
    // five, in order), since the engine's first spelling is often a variant missing from the emoji
    // data. Otherwise the query itself.
    fun queries(state: KhmerRenderState?): List<String> {
        val prefix = committedBeforeComposition() ?: return listOf(query)
        return spellings(state).map { prefix + it }
    }

    // Row 2: the Khmer queries' results, then the English ones for the roman.
    fun results(catalog: EmojiCatalog, state: KhmerRenderState?): List<String> =
        catalog.search(queries(state), englishQuery())

    // The roman searched against the English words: the word being typed (committed roman is not
    // kept), else the query when it is plain letters (typed in English mode); null otherwise.
    fun englishQuery(): String? {
        val roman = handler.composingRoman
        if (roman.isNotEmpty()) return roman
        return query.takeIf { it.isNotBlank() && PLAIN_LETTERS.matches(it) }
    }

    // What the field shows, given the handler's last rendered state. While a word is typed: the
    // committed query before it + its first Khmer spelling, the caret at the end (the roman only
    // until a spelling arrives). Otherwise the query with its caret.
    fun field(state: KhmerRenderState?): EmojiSearchField {
        val prefix = committedBeforeComposition()
        val first = spellings(state).firstOrNull()
        if (prefix == null || first == null) return EmojiSearchField(query, router.buffer.caret)
        val text = prefix + first
        return EmojiSearchField(text, text.length, handler.composingRoman)
    }

    // The query before the word being typed (the buffer holds that word's roman after it), or
    // null when nothing is composing.
    private fun committedBeforeComposition(): String? {
        val roman = handler.composingRoman
        if (roman.isEmpty()) return null
        val romanBeforeCaret = roman.substring(0, (handler.romanCursor ?: roman.length).coerceIn(0, roman.length))
        return router.buffer.textBeforeCursor.removeSuffix(romanBeforeCaret)
    }

    private fun spellings(state: KhmerRenderState?): List<String> {
        if (state == null) return emptyList()
        val phrases = state.phraseCandidates.map { it.text }
        return (phrases.ifEmpty { state.candidates }).filter { it.isNotEmpty() }.distinct().take(MAX_SPELLINGS)
    }

    fun typeEmoji(emoji: String) {
        if (router.searching) router.app.insertText(emoji) else handler.insertQuickAccess(emoji)
    }

    private companion object {
        const val MAX_SPELLINGS = 5
        val PLAIN_LETTERS = Regex("[A-Za-z ]+")
    }
}
