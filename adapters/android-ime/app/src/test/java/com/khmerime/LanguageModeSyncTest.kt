package com.khmerime

import com.khmerime.input.EnterBehavior
import com.khmerime.input.KeyboardState
import com.khmerime.input.KhmerDispatcher
import com.khmerime.input.KhmerImeSession
import com.khmerime.input.KhmerInputHandler
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.LanguageMode
import com.khmerime.input.SynchronousDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// The lit language key and the letters typed agree, from one field to the next. The service
// builds a handler per field around one session, one session queue and one LanguageMode.
class LanguageModeSyncTest {
    private val session = KhmerImeSession()
    private val languageMode = LanguageMode()

    private fun openField(
        dispatcher: KhmerDispatcher = SynchronousDispatcher(),
    ): Pair<KhmerInputHandler, InMemoryTextProxy> {
        val field = InMemoryTextProxy()
        val handler = KhmerInputHandler(field, session, dispatcher, languageMode = languageMode)
        handler.focusIn()
        return handler to field
    }

    private fun type(word: String, into: KhmerInputHandler) {
        for (ch in word) into.sendChar(ch.toString())
    }

    // ── English across fields ─────────────────────────────────────────────────

    @Test
    fun englishStaysOnInTheNextField() {
        val (first, _) = openField()
        first.toggleEnglish()
        first.focusOut()

        val (next, field) = openField()

        assertEquals(KeyboardState.English, next.keyboardState)
        type("hi", into = next)
        next.sendSpace()
        assertEquals("hi ", field.text)
    }

    @Test
    fun englishTurnedOffStaysOffInTheNextField() {
        val (first, _) = openField()
        first.toggleEnglish()
        val (second, _) = openField()
        second.toggleEnglish()

        val (third, field) = openField()

        assertEquals(KeyboardState.Qwerty, third.keyboardState)
        type("khnhom", into = third)
        third.sendSpace()
        assertEquals("ខ្ញុំ", field.text)
    }

    @Test
    fun aFieldOpenedInEnglishSuggestsForTheWordAtTheCaret() {
        languageMode.isEnglish = true
        val field = InMemoryTextProxy().apply { insertText("hel") }
        val handler = KhmerInputHandler(field, session, SynchronousDispatcher(), { listOf("$it!") }, languageMode)
        var shown: List<String> = emptyList()
        handler.onEnglishSuggestions = { shown = it }

        handler.focusIn()

        assertEquals(listOf("hel!"), shown)
    }

    // ── ✦ ends with its field ─────────────────────────────────────────────────

    @Test
    fun suggestCharacterIsNotCarriedToTheNextField() {
        val (first, _) = openField()
        first.toggleSuggestCharacter()
        first.focusOut()

        val (next, field) = openField()

        assertEquals(KeyboardState.Qwerty, next.keyboardState)
        type("khnhom", into = next)
        next.sendSpace()
        assertEquals("the typed word is committed", "ខ្ញុំ", field.text)
    }

    @Test
    fun enterCommitsTheWordInTheFieldAfterSuggestCharacter() {
        val (first, _) = openField()
        first.toggleSuggestCharacter()
        first.focusOut()

        val (next, field) = openField()
        next.enterBehavior = EnterBehavior.Newline
        type("khnhom", into = next)
        next.sendReturn()

        assertEquals("ខ្ញុំ", field.text)
    }

    // ── EN out of ✦ ───────────────────────────────────────────────────────────

    @Test
    fun englishFromSuggestCharacterThenBackToKhmerCommitsTheWord() {
        val (handler, field) = openField()
        handler.toggleSuggestCharacter()
        handler.toggleEnglish()
        type("ok", into = handler)
        handler.toggleEnglish()

        type("khnhom", into = handler)
        handler.sendSpace()

        assertEquals("okខ្ញុំ", field.text)
    }

    @Test
    fun aLookupFinishingAfterEnglishIsNotDrawn() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, _) = openField(dispatcher)
        handler.toggleSuggestCharacter()
        dispatcher.drain()
        val drawn = mutableListOf<KhmerRenderState>()
        handler.onRender = { drawn.add(it) }

        handler.sendChar("k")
        handler.toggleEnglish()
        dispatcher.drain()

        assertTrue("✦ candidates drawn in English: $drawn", drawn.all { it.candidates.isEmpty() })
    }

    // Backspace over ✦ candidates starts the lookup again; EN pressed before that lands wins.
    @Test
    fun aLookupResetFinishingAfterEnglishKeepsEnglishOn() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, field) = openField(dispatcher)
        handler.toggleSuggestCharacter()
        handler.sendChar("k")
        dispatcher.drain()

        handler.sendBackspace()
        handler.toggleEnglish()
        dispatcher.drain()

        assertEquals(KeyboardState.English, handler.keyboardState)
        type("ok", into = handler)
        handler.toggleEnglish()
        type("khnhom", into = handler)
        handler.sendSpace()
        dispatcher.drain()
        assertEquals("okខ្ញុំ", field.text)
    }

    // ── The session queue ─────────────────────────────────────────────────────

    // A commit still on the queue lands before ✦ starts its lookup, so its word is kept.
    @Test
    fun suggestCharacterWaitsBehindACommitOnTheQueue() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, field) = openField(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        handler.toggleSuggestCharacter()

        dispatcher.drain()

        assertEquals("ខ្ញុំ", field.text)
    }

    @Test
    fun leavingSuggestCharacterWaitsBehindALookupOnTheQueue() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, field) = openField(dispatcher)
        handler.toggleSuggestCharacter()
        handler.sendChar("k")
        handler.toggleSuggestCharacter()
        type("khnhom", into = handler)
        handler.sendSpace()

        dispatcher.drain()

        assertEquals(KeyboardState.Qwerty, handler.keyboardState)
        assertEquals("ខ្ញុំ", field.text)
    }

    @Test
    fun pickingACharacterThenLeavingKeepsTheNextWord() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, field) = openField(dispatcher)
        handler.toggleSuggestCharacter()
        handler.sendChar("k")
        dispatcher.drain()

        handler.selectCandidate(0)
        val picked = field.text
        assertFalse(picked.isEmpty())
        handler.toggleSuggestCharacter()
        type("khnhom", into = handler)
        handler.sendSpace()
        dispatcher.drain()

        assertEquals(picked + "ខ្ញុំ", field.text)
    }
}
