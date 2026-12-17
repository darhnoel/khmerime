package com.khmerime

import com.khmerime.emoji.EmojiCatalog
import com.khmerime.emoji.EmojiSearchInput
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.EmojiSearchBuffer
import com.khmerime.input.KhmerImeSession
import com.khmerime.input.KhmerInputHandler
import com.khmerime.input.RoutingTextProxy
import com.khmerime.input.SynchronousDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

// EmojiSearchInputTest
// ====================
// The one handler types the search query: while searching its edits go to the search buffer, the
// app's field is untouched, and emoji always go to the app. Real Rust session via JNI.

class EmojiSearchInputTest {

    private val app = InMemoryTextProxy()
    private val router = RoutingTextProxy(app)
    private val handler = KhmerInputHandler(router, KhmerImeSession(), SynchronousDispatcher()).also { it.focusIn() }
    private val search = EmojiSearchInput(handler, router, learningAllowed = true)

    private var rendered: KhmerRenderState? = null

    init {
        handler.onRender = { rendered = it }
    }

    private val catalog: EmojiCatalog by lazy {
        val file = listOf(
            java.io.File("../../../data/emoji/emoji-km.tsv"),
            java.io.File("../../data/emoji/emoji-km.tsv"),
        ).first { it.isFile }
        EmojiCatalog.parse(file.readText())
    }

    private fun type(word: String, into: KhmerInputHandler = handler) {
        for (ch in word) into.sendChar(ch.toString())
    }

    // What the normal typing flow puts in a plain text field for `roman` + Enter.
    private fun committedInAField(roman: String): String {
        val field = InMemoryTextProxy()
        val reference = KhmerInputHandler(field, KhmerImeSession(), SynchronousDispatcher()).also { it.focusIn() }
        type(roman, reference)
        reference.sendReturn()
        return field.text
    }

    @Test
    fun typedQuery_landsInTheSearchBuffer_notTheApp() {
        search.enter()

        type("srolanh")
        assertEquals("the roman shows while typing", "srolanh", search.query)
        handler.sendReturn()

        val khmer = committedInAField("srolanh")
        assertTrue("the field flow commits Khmer: '$khmer'", khmer.isNotEmpty() && khmer != "srolanh")
        assertEquals(khmer, search.query)
        assertEquals("", app.text)
    }

    @Test
    fun emoji_goToTheApp_andTheQueryStays() {
        search.enter()
        type("srolanh")
        handler.sendReturn()

        search.typeEmoji("❤️")
        search.typeEmoji("🥰")

        assertEquals("❤️🥰", app.text)
        assertEquals(committedInAField("srolanh"), search.query)
    }

    @Test
    fun leaving_commitsIntoTheBuffer_clearsTheQuery_andPointsBackAtTheApp() {
        search.enter()
        type("srolanh")

        search.leave()

        assertEquals("nothing of the query reaches the app", "", app.text)
        assertEquals("", search.query)
        type("a")
        handler.sendSpace()
        assertTrue("typing reaches the app again: '${app.text}'", app.text.isNotEmpty())
    }

    @Test
    fun emoji_outsideSearch_goToTheApp() {
        search.typeEmoji("🔥")

        assertEquals("🔥", app.text)
    }

    @Test
    fun router_readsTheBufferWhileSearching() {
        app.insertText("hello")
        search.enter()
        type("srolanh")

        assertEquals("srolanh", router.textBeforeCursor)
        search.leave()
        assertEquals("hello", router.textBeforeCursor)
    }

    // ── Queries ───────────────────────────────────────────────────────────────

    @Test
    fun composingWord_searchesEveryCandidateSpelling() {
        search.enter()

        type("srolanh")

        val queries = search.queries(rendered)
        assertTrue("at most five spellings: $queries", queries.size in 2..5)
        assertEquals(listOf("❤️", "🥰", "😍"), catalog.search(queries).take(3))
    }

    @Test
    fun composingWord_spellingsFollowTheCommittedQuery() {
        search.enter()
        type("srolanh")
        handler.sendSpace()
        val committed = search.query

        type("srolanh")

        val queries = search.queries(rendered)
        assertTrue(queries.isNotEmpty())
        queries.forEach { assertTrue("'$it' starts with '$committed'", it.startsWith(committed) && it.length > committed.length) }
    }

    @Test
    fun nothingComposing_searchesTheBufferText() {
        search.enter()
        type("srolanh")
        handler.sendReturn()

        assertEquals(listOf(search.query), search.queries(rendered))
    }

    // ── The field ─────────────────────────────────────────────────────────────

    @Test
    fun composingWord_fieldShowsTheFirstKhmerSpelling_notTheRoman() {
        search.enter()

        type("srolanh")

        val state = rendered!!
        val first = state.phraseCandidates.firstOrNull()?.text ?: state.candidates.first()
        val field = search.field(state)
        assertEquals(first, field.text)
        assertTrue("no roman in '${field.text}'", !field.text.contains("srolanh"))
        assertEquals("the roman follows in grey", "srolanh", field.roman)
        assertEquals("caret after the Khmer", field.text.length, field.caret)
    }

    @Test
    fun composingWord_fieldFollowsTheCommittedQuery() {
        search.enter()
        type("srolanh")
        handler.sendSpace()
        val committed = search.query

        type("srolanh")

        val state = rendered!!
        val first = state.phraseCandidates.firstOrNull()?.text ?: state.candidates.first()
        assertEquals(committed + first, search.field(state).text)
    }

    @Test
    fun composingWord_withoutASpellingYet_fieldShowsTheRoman() {
        search.enter()
        type("srolanh")

        val field = search.field(null)

        assertEquals("srolanh", field.text)
        assertEquals(7, field.caret)
    }

    @Test
    fun nothingComposing_fieldShowsTheQueryWithItsCaret() {
        search.enter()
        type("srolanh")
        handler.sendReturn()

        val field = search.field(rendered)

        assertEquals(search.query, field.text)
        assertEquals(search.query.length, field.caret)
        assertEquals(null, field.roman)
    }

    // ── Results: Khmer spellings, then English for the roman ──────────────────

    @Test
    fun results_srolanh_startWithTheKhmerHearts() {
        search.enter()

        type("srolanh")

        assertEquals(listOf("❤️", "🥰", "😍"), search.results(catalog, rendered).take(3))
    }

    @Test
    fun results_love_includeTheRedHeart() {
        search.enter()

        type("love")

        assertTrue(search.results(catalog, rendered).contains("❤️"))
    }

    @Test
    fun results_englishTypedInEnglishMode_searchTheBufferText() {
        search.enter()
        handler.toggleEnglish()

        type("love")

        assertEquals("love", search.query)
        assertTrue(search.results(catalog, rendered).contains("❤️"))
    }

    @Test
    fun englishQuery_isTheComposingRoman_orAPlainLetterBuffer() {
        search.enter()
        type("srolanh")
        assertEquals("srolanh", search.englishQuery())
        handler.sendReturn()
        assertEquals("committed Khmer is not English", null, search.englishQuery())
    }

    // ── The buffer ────────────────────────────────────────────────────────────

    @Test
    fun buffer_editsAtTheCaret_andReportsEachChange() {
        var changes = 0
        val buffer = EmojiSearchBuffer().apply { onChange = { changes++ } }

        buffer.insertText("abc")
        buffer.moveCaret(-1)
        buffer.insertText("X")
        buffer.deleteBackward()
        buffer.deleteBackward()

        assertEquals("ac", buffer.text)
        assertEquals(1, buffer.caret)
        assertEquals("a", buffer.textBeforeCursor)
        assertEquals("c", buffer.textAfterCursor)
        assertEquals(5, changes)
    }

    @Test
    fun buffer_isOneLine_andDeletesAroundTheCaret() {
        val buffer = EmojiSearchBuffer()
        buffer.insertText("ab\ncd")
        buffer.moveCaret(-1)

        buffer.deleteAround(1, 1)

        assertEquals("ab", buffer.text)
        buffer.clear()
        assertEquals("", buffer.text)
        assertEquals(0, buffer.caret)
    }
}
