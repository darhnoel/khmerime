package com.khmerime

import android.view.inputmethod.EditorInfo
import com.khmerime.input.EnterBehavior
import com.khmerime.input.KhmerDispatcher
import com.khmerime.input.KhmerInputHandler
import com.khmerime.input.KhmerImeSession
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.KeyboardState
import com.khmerime.input.NextWordKind
import com.khmerime.input.NextWordRow
import com.khmerime.input.ShiftState
import com.khmerime.input.SynchronousDispatcher
import org.junit.Assert.*
import org.junit.Test

// KhmerInputHandlerBehaviorTest
// =============================
// Integration tests: real Rust session via JNI, in-memory TextProxy.
// Mirrors KeyboardInputHandlerTests on iOS — behavior only, never internals.
//
// Uses SynchronousDispatcher so every test stays deterministic without
// needing to await a background thread.

class KhmerInputHandlerBehaviorTest {

    private fun makeHandler(
        dispatcher: KhmerDispatcher = SynchronousDispatcher(),
        session: KhmerImeSession = KhmerImeSession(),
    ): Pair<KhmerInputHandler, InMemoryTextProxy> {
        val textField = InMemoryTextProxy()
        val handler = KhmerInputHandler(textField, session, dispatcher)
        handler.focusIn()
        return Pair(handler, textField)
    }

    private fun type(word: String, into: KhmerInputHandler) {
        for (ch in word) into.sendChar(ch.toString())
    }

    // ── Lifecycle ─────────────────────────────────────────────────────────────

    @Test
    fun focusLifecycleDoesNotEditTextField() {
        val (handler, textField) = makeHandler()

        handler.focusOut()

        assertTrue("focusIn + focusOut must leave text empty", textField.text.isEmpty())
    }

    @Test
    fun quickAccessInsertsExactRepeatedUnicodeAndReplacesSelection() {
        val (handler, textField) = makeHandler()
        textField.insertText("replace me")
        textField.setSelection("replace me")

        handler.insertQuickAccess("ៈ")
        handler.insertQuickAccess("។")

        assertEquals("ៈ។", textField.text)
    }

    // ── Selection delete ───────────────────────────────────────────────────────

    @Test
    fun backspaceDeletesEntireSelectionNotOneChar() {
        val (handler, textField) = makeHandler()
        textField.insertText("hello world")
        textField.setSelection("world")   // "world" is selected

        handler.sendBackspace()

        assertEquals(
            "backspace with a selection must delete the whole selection",
            "hello ", textField.text,
        )
    }

    @Test
    fun backspaceWithoutSelectionStillDeletesOneChar() {
        val (handler, textField) = makeHandler()
        textField.insertText("abc")

        handler.sendBackspace()

        assertEquals("backspace with no selection deletes a single char", "ab", textField.text)
    }

    // ── External clear (e.g. search-box ✖) ──────────────────────────────────────

    @Test
    fun externalFieldClearResetsCompositionAndStrip() {
        val (handler, textField) = makeHandler()
        var lastCandidates: List<String> = listOf("stale")
        handler.onRender = { state -> lastCandidates = state.candidates }
        type("nh", into = handler)                       // build a composition + candidates

        // The host clears the field externally (search-box ✖ / select-all-delete);
        // the keyboard is told via a selection update, not a key.
        textField.clearExternally()
        handler.externalTextDidChange()

        assertTrue(
            "after an external field clear, the suggestion strip must be cleared; got $lastCandidates",
            lastCandidates.isEmpty(),
        )

        // And the buffer is reset: typing starts a FRESH composition, not appended
        // to the stale one.
        type("k", into = handler)
        assertEquals("roman preedit restarts fresh after external clear", "k", textField.text)
    }

    @Test
    fun externalTextDidChangeIsNoOpWhenBufferStillMatches() {
        val (handler, textField) = makeHandler()
        type("nh", into = handler)
        val before = textField.text

        handler.externalTextDidChange()                  // field still ends with our buffer

        assertEquals("no external change → field untouched", before, textField.text)
    }

    // ── Tracer bullet ──────────────────────────────────────────────────────────

    @Test
    fun typingRomanTextShowsPreeditInTextField() {
        val (handler, textField) = makeHandler()

        type("nh", into = handler)

        assertEquals("text field must reflect roman preedit speculatively", "nh", textField.text)
    }

    @Test
    fun literalKeycapCommitsVisibleCompositionThenInsertsItsLabel() {
        val (handler, textField) = makeHandler()
        type("nhom", into = handler)

        handler.sendLiteralKeycap("!")

        assertFalse("the Roman composition must be replaced", textField.text.contains("nhom"))
        assertTrue("the committed Khmer must be followed by the literal label", textField.text.endsWith("!"))
        assertEquals("only the final character is literal", 1, textField.text.count { it == '!' })
    }

    @Test
    fun sendCharRunsSessionWorkThroughInjectedDispatcher() {
        val recorder = RecordingDispatcher()
        val (handler, _) = makeHandler(dispatcher = recorder)
        recorder.onSessionCalls = 0                      // focusIn's own session work
        recorder.onMainCalls = 0

        handler.sendChar("n")

        assertEquals("sendChar must run the session call via dispatcher.onSession", 1, recorder.onSessionCalls)
        assertEquals("sendChar must run its render via dispatcher.onMain", 1, recorder.onMainCalls)
    }

    @Test
    fun returnWithoutCompositionInsertsNewline() {
        val (handler, textField) = makeHandler()

        handler.sendReturn()

        assertEquals("empty preedit + Return must insert newline", "\n", textField.text)
    }

    // ── Editor Action (Enter honors the field's Search/Go/Send action) ──────────

    @Test
    fun returnWithoutCompositionPerformsEditorActionWhenFieldDeclaresOne() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.PerformAction(EditorInfo.IME_ACTION_SEARCH)

        handler.sendReturn()

        assertEquals(
            "Enter must perform the field's Editor Action",
            EditorInfo.IME_ACTION_SEARCH,
            textField.lastEditorAction,
        )
        assertEquals("performing an action must not insert a newline/space", "", textField.text)
    }

    @Test
    fun returnWhileComposingCommitsOnly_thenSecondEnterPerformsAction() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.PerformAction(EditorInfo.IME_ACTION_SEARCH)

        type("nhom", into = handler)
        handler.sendReturn() // first Enter: confirm/commit only

        assertFalse("first Enter must commit the Khmer", textField.text.isEmpty())
        assertFalse("committed text must not be roman", textField.text.contains("nhom"))
        assertNull(
            "first Enter must NOT perform the action — that's the two-step confirm",
            textField.lastEditorAction,
        )

        handler.sendReturn() // second Enter: now perform the action

        assertEquals(
            "second Enter (buffer empty) performs the Editor Action",
            EditorInfo.IME_ACTION_SEARCH,
            textField.lastEditorAction,
        )
    }

    // ── English Shift ─────────────────────────────────────────────────────────

    @Test
    fun englishShiftCapitalisesOnlyTheNextLetter() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()

        handler.tapShift(nowMs = 0)
        type("ok", into = handler)

        assertEquals("Ok", textField.text)
        assertEquals(ShiftState.Off, handler.shiftState)
    }

    @Test
    fun englishCapsLockCapitalisesUntilTurnedOff() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()

        handler.tapShift(nowMs = 0)
        handler.tapShift(nowMs = 100)
        type("ok", into = handler)
        handler.tapShift(nowMs = 5_000)
        type("a", into = handler)

        assertEquals("OKa", textField.text)
    }

    @Test
    fun shiftChangesAreReportedSoKeycapsCanRedraw() {
        val (handler, _) = makeHandler()
        val seen = mutableListOf<ShiftState>()
        handler.onShiftChange = { seen += it }
        handler.toggleEnglish()

        handler.tapShift(nowMs = 0)
        type("a", into = handler)
        type("b", into = handler)

        assertEquals("no report when a letter leaves Shift unchanged",
            listOf(ShiftState.Once, ShiftState.Off), seen)
    }

    @Test
    fun leavingEnglishModeTurnsShiftOff() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()
        handler.tapShift(nowMs = 0)
        handler.tapShift(nowMs = 100)

        handler.toggleEnglish()
        handler.toggleEnglish()
        type("a", into = handler)

        assertEquals("a", textField.text)
    }

    @Test
    fun shiftDoesNothingOutsideEnglishMode() {
        val (handler, _) = makeHandler()
        handler.tapShift(nowMs = 0)
        assertEquals(ShiftState.Off, handler.shiftState)
    }

    // ── English suggestions ───────────────────────────────────────────────────

    private fun englishHandler(): Triple<KhmerInputHandler, InMemoryTextProxy, () -> List<String>> {
        val (handler, textField) = makeHandler()
        var latest = emptyList<String>()
        handler.onEnglishSuggestions = { latest = it }
        handler.toggleEnglish()
        return Triple(handler, textField) { latest }
    }

    @Test
    fun englishTypingOffersMostCommonCompletions() {
        val (handler, _, suggestions) = englishHandler()
        type("th", into = handler)
        assertEquals(listOf("the", "that", "this"), suggestions())
    }

    @Test
    fun capitalisedEnglishWordGetsCapitalisedSuggestions() {
        val (handler, _, suggestions) = englishHandler()
        handler.tapShift(nowMs = 0)
        type("th", into = handler)
        assertEquals(listOf("The", "That", "This"), suggestions())
    }

    @Test
    fun pickingASuggestionReplacesTheWordAndAddsASpace() {
        val (handler, textField, suggestions) = englishHandler()
        type("hi wh", into = handler)

        handler.selectEnglishSuggestion("what")

        assertEquals("hi what ", textField.text)
        assertTrue("a finished word leaves nothing to complete", suggestions().isEmpty())
    }

    @Test
    fun spaceEndsTheWordAndClearsSuggestions() {
        val (handler, _, suggestions) = englishHandler()
        type("th", into = handler)
        handler.sendSpace()
        assertTrue(suggestions().isEmpty())
    }

    @Test
    fun backspaceUpdatesSuggestions() {
        val (handler, _, suggestions) = englishHandler()
        type("thq", into = handler)
        assertTrue(suggestions().isEmpty())
        handler.sendBackspace()
        assertEquals(listOf("the", "that", "this"), suggestions())
    }

    @Test
    fun leavingEnglishClearsSuggestions() {
        val (handler, _, suggestions) = englishHandler()
        type("th", into = handler)
        handler.toggleEnglish()
        assertTrue(suggestions().isEmpty())
    }

    @Test
    fun returnInEnglishModePerformsEditorActionWhenFieldDeclaresOne() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.PerformAction(EditorInfo.IME_ACTION_SEARCH)
        handler.toggleEnglish()

        handler.sendReturn()

        assertEquals(
            "English-mode Enter must perform the Editor Action, not insert a newline",
            EditorInfo.IME_ACTION_SEARCH,
            textField.lastEditorAction,
        )
    }

    @Test
    fun returnAfterSpaceCommitPerformsEditorActionWithNoStraySpace() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.PerformAction(EditorInfo.IME_ACTION_SEARCH)

        type("nhom", into = handler)
        handler.sendSpace()
        handler.sendReturn()

        assertEquals(
            "Editor Action must fire",
            EditorInfo.IME_ACTION_SEARCH,
            textField.lastEditorAction,
        )
        assertFalse(
            "Space commit leaves no space before the action; got '${textField.text}'",
            textField.text.endsWith(" "),
        )
    }

    @Test
    fun returnSendsRealEnterKeyForSingleLineFieldWithNoAction() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.SendEnterKey

        handler.sendReturn()

        assertEquals("Enter must send a real KEYCODE_ENTER key event", 1, textField.enterKeyCount)
        assertEquals("it must not commit a literal newline (the bug)", "", textField.text)
    }

    @Test
    fun returnInEnglishModeSendsRealEnterKeyForNoActionField() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.SendEnterKey
        handler.toggleEnglish()

        handler.sendReturn()

        assertEquals("English-mode Enter must send a real Enter key event", 1, textField.enterKeyCount)
    }

    @Test
    fun returnAfterSpaceCommitSendsEnterKeyWithNoStraySpace() {
        val (handler, textField) = makeHandler()
        handler.enterBehavior = EnterBehavior.SendEnterKey

        type("nhom", into = handler)
        handler.sendSpace()
        handler.sendReturn()

        assertEquals("Enter key must be sent", 1, textField.enterKeyCount)
        assertFalse("Space commit leaves no space", textField.text.endsWith(" "))
    }

    @Test
    fun returnAfterSpaceCommitTypesNewlineWithNoStraySpace() {
        val (handler, textField) = makeHandler()
        type("nhom", into = handler)

        handler.sendSpace()
        handler.sendReturn()

        assertTrue("return must insert newline", textField.text.endsWith("\n"))
        assertFalse(
            "Space commit leaves no space before the newline; got '${textField.text}'",
            textField.text.endsWith(" \n"),
        )
    }

    @Test
    fun suggestCharacterModeWithCompositionDiscardsRomanText() {
        val (handler, textField) = makeHandler()
        type("nhom", into = handler)

        handler.toggleSuggestCharacter()

        assertEquals(
            "💡 with active composition must enter Suggest Character mode",
            KeyboardState.SuggestCharacter,
            handler.keyboardState,
        )
        assertEquals(
            "entering Suggest Character mode must discard active roman composition",
            "",
            textField.text,
        )

        handler.toggleSuggestCharacter()

        assertEquals(
            "second 💡 tap must return to QWERTY",
            KeyboardState.Qwerty,
            handler.keyboardState,
        )
    }

    @Test
    fun spaceInSuggestCharacterModeTypesASpace() {
        val (handler, textField) = makeHandler()
        handler.toggleSuggestCharacter()

        handler.sendSpace()

        assertEquals(" ", textField.text)
    }

    @Test
    fun suggestCharacterModeUsesQwertyKeysToRenderCharacterCandidatesWithoutEditingText() {
        val (handler, textField) = makeHandler()

        handler.toggleSuggestCharacter()
        val textBeforeSuggestCharacter = textField.text
        var renderedCandidates: List<String> = emptyList()
        handler.onRender = { state -> renderedCandidates = state.candidates }

        handler.sendChar("k")

        assertEquals(
            "💡 must enter Suggest Character mode",
            KeyboardState.SuggestCharacter,
            handler.keyboardState,
        )
        assertEquals(
            "QWERTY keys in Suggest Character mode must not insert roman chars",
            textBeforeSuggestCharacter,
            textField.text,
        )
        assertTrue(
            "QWERTY key k in Suggest Character mode must render Khmer candidates; got $renderedCandidates",
            renderedCandidates.contains("ក"),
        )
    }

    @Test
    fun suggestCharacterKeyRenderHappensWhileInSuggestCharacterState() {
        val (handler, _) = makeHandler()
        handler.toggleSuggestCharacter()

        var stateAtRenderTime: KeyboardState? = null
        var renderedCandidates: List<String> = emptyList()
        handler.onRender = { state ->
            stateAtRenderTime = handler.keyboardState
            renderedCandidates = state.candidates
        }

        handler.sendChar("k")

        assertEquals(
            "QWERTY key render must happen while keyboardState is SuggestCharacter",
            KeyboardState.SuggestCharacter,
            stateAtRenderTime,
        )
        assertTrue(
            "Suggest Character candidates for k must include ក; got $renderedCandidates",
            renderedCandidates.contains("ក"),
        )
    }

    @Test
    fun suggestCharacterCandidateSelectionInsertsKhmerAndResetsSuggestions() {
        val (handler, textField) = makeHandler()
        handler.toggleSuggestCharacter()
        handler.sendChar("k")

        var resetCount = 0
        handler.onSuggestCharacterReset = { resetCount += 1 }

        handler.selectCandidate(0)

        assertFalse(
            "selecting a Suggest Character candidate must insert text into the text field",
            textField.text.isEmpty(),
        )
        assertTrue(
            "inserted text must be Khmer Unicode; got '${textField.text}'",
            textField.text.all { it.code in 0x1780..0x17FF },
        )
        assertEquals(
            "Suggest Character selection must reset suggestions",
            1,
            resetCount,
        )
        assertEquals(
            "Suggest Character candidate selection keeps Suggest Character mode on",
            KeyboardState.SuggestCharacter,
            handler.keyboardState,
        )
    }

    @Test
    fun sendBackspaceRunsSessionWorkThroughInjectedDispatcher() {
        val recorder = RecordingDispatcher()
        val (handler, _) = makeHandler(dispatcher = recorder)
        type("n", into = handler)
        recorder.onSessionCalls = 0
        recorder.onMainCalls = 0

        handler.sendBackspace()

        assertEquals("sendBackspace must run the session call via dispatcher.onSession", 1, recorder.onSessionCalls)
        assertEquals("sendBackspace must run its render via dispatcher.onMain", 1, recorder.onMainCalls)
    }

    @Test
    fun backspaceDeletesRomanPreeditCharacter() {
        val (handler, textField) = makeHandler()
        type("nh", into = handler)

        handler.sendBackspace()

        assertEquals("backspace must shorten text by one char", "n", textField.text)
    }

    // ── Backspace hold-repeat ─────────────────────────────────────────────────

    @Test
    fun backspaceHoldFiredDeletesFromFieldWithoutSessionCall() {
        val recorder = RecordingDispatcher()
        val (handler, textField) = makeHandler(dispatcher = recorder)
        type("nh", into = handler)
        recorder.onSessionCalls = 0

        handler.backspaceHoldFired()

        assertEquals("each hold tick must delete one char from the field", "n", textField.text)
        assertEquals(
            "backspaceHoldFired must not call the session directly — backspaceHoldEnded batches it",
            0,
            recorder.onSessionCalls,
        )
    }

    @Test
    fun backspaceHoldEndedBatchesPendingHoldTicksIntoOneSessionCall() {
        val recorder = RecordingDispatcher()
        val (handler, textField) = makeHandler(dispatcher = recorder)
        type("nhom", into = handler)
        recorder.onSessionCalls = 0

        handler.backspaceHoldFired()
        handler.backspaceHoldFired()
        handler.backspaceHoldFired()
        recorder.onSessionCalls = 0
        handler.backspaceHoldEnded()

        assertEquals(
            "backspaceHoldEnded must run exactly one batched session call for all pending ticks",
            1,
            recorder.onSessionCalls,
        )
        assertEquals("n", textField.text)
    }

    @Test
    fun backspaceHoldEndedWithNoPendingTicksIsNoOp() {
        val recorder = RecordingDispatcher()
        val (handler, _) = makeHandler(dispatcher = recorder)
        recorder.onSessionCalls = 0                      // focusIn's own session work
        recorder.onMainCalls = 0

        handler.backspaceHoldEnded()

        assertEquals("no pending ticks must mean no session call at all", 0, recorder.onSessionCalls)
    }

    // ── Roman cursor (space-bar slide) ────────────────────────────────────────

    @Test
    fun slideLeftThenFixALetterKeepsTheRestOfThePhrase() {
        val (handler, textField) = makeHandler()
        type("knhomtouphsar", into = handler)

        repeat(5) { assertTrue(handler.moveCursor(-1)) }
        assertEquals(8, handler.romanCursor)
        handler.sendBackspace()
        handler.sendChar("v")

        assertEquals("knhomtovphsar", textField.text)
        assertEquals(8, handler.romanCursor)
    }

    @Test
    fun spaceRightAfterAMidRomanEditCommitsTheEditedPhrase() {
        val (handler, textField) = makeHandler()
        type("knhomtouphsar", into = handler)
        repeat(5) { handler.moveCursor(-1) }
        handler.sendBackspace()
        handler.sendChar("v")

        handler.sendSpace()

        val (reference, referenceField) = makeHandler()
        type("knhomtovphsar", into = reference)
        reference.sendSpace()
        assertEquals(referenceField.text, textField.text)
        assertEquals(null, handler.romanCursor)
    }

    // The fixed letter's decode still waits for the typing pause when Space comes.
    @Test
    fun spaceBeforeTheFixedLetterDecodesCommitsTheFixedWord() {
        val dispatcher = RecordingDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhomtov", into = handler)
        repeat(3) { handler.moveCursor(-1) }
        handler.sendBackspace()
        handler.sendChar("m")

        handler.sendSpace()

        val (reference, referenceField) = makeHandler()
        type("khnhomtov", into = reference)
        reference.sendSpace()
        assertEquals(referenceField.text, textField.text)
    }

    // A busy device: the ⌫ decode is still running when Space and the next word come.
    @Test
    fun spaceWhileTheSessionIsBusyCommitsTheFixedWordInKeystrokeOrder() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        dispatcher.drain()
        type("khnhomtov", into = handler)
        repeat(3) { handler.moveCursor(-1) }
        handler.sendBackspace()
        handler.sendChar("m")
        handler.sendSpace()
        type("tov", into = handler)

        dispatcher.drain()

        val (reference, referenceField) = makeHandler()
        type("khnhomtov", into = reference)
        reference.sendSpace()
        type("tov", into = reference)
        assertEquals(referenceField.text, textField.text)
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }
        dispatcher.drain()
        assertEquals("the session composes only the new word", "tov", target?.roman)
    }

    @Test
    fun backspaceBeforeTheCommitLandsDeletesFromTheCommittedKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        textField.insertText("ក")
        type("khnhom", into = handler)
        handler.sendSpace()
        handler.sendBackspace()

        dispatcher.drain()

        assertEquals("កខ្ញុ", textField.text)
    }

    @Test
    fun returnBeforeTheCommitLandsPerformsTheActionWithNoStraySpace() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        handler.enterBehavior = EnterBehavior.PerformAction(EditorInfo.IME_ACTION_SEARCH)
        type("khnhom", into = handler)
        handler.sendSpace()
        handler.sendReturn()

        dispatcher.drain()

        assertEquals("ខ្ញុំ", textField.text)
        assertEquals(EditorInfo.IME_ACTION_SEARCH, textField.lastEditorAction)
    }

    @Test
    fun keycapBeforeTheCommitLandsGoesAfterTheKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        handler.sendLiteralKeycap("។")

        dispatcher.drain()

        assertEquals("ខ្ញុំ។", textField.text)
    }

    // A top-row digit long-press mid-word commits the word, then types the digit.
    @Test
    fun hintDigitMidWordCommitsTheWordThenInsertsTheDigit() {
        val (handler, textField) = makeHandler()
        type("khnhom", into = handler)

        handler.sendLiteralKeycap("១")

        assertEquals("ខ្ញុំ១", textField.text)
    }

    @Test
    fun hintDigitMidWordKeepsOrderWhenTheCommitIsQueued() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)

        handler.sendLiteralKeycap("១")
        dispatcher.drain()

        assertEquals("ខ្ញុំ១", textField.text)
    }

    @Test
    fun slideBeforeTheCommitLandsDoesNothing() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        textField.insertText("ក")
        type("khnhom", into = handler)
        handler.sendSpace()

        assertFalse(handler.moveCursor(-1))
        dispatcher.drain()

        assertEquals("កខ្ញុំ", textField.text)
    }

    @Test
    fun leavingTheFieldBeforeTheCommitLandsKeepsTheKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        dispatcher.runDelayed()
        handler.sendSpace()
        handler.focusOut()

        dispatcher.drain()

        assertEquals("ខ្ញុំ", textField.text)
    }

    @Test
    fun englishToggleWhileTheSessionIsBusyEndsTheCompositionInOrder() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, _) = makeHandler(dispatcher)
        type("nhom", into = handler)
        handler.toggleEnglish()
        handler.toggleEnglish()
        type("ka", into = handler)

        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }
        dispatcher.drain()

        assertEquals("ka", target?.roman)
    }

    @Test
    fun englishTypedBeforeTheCommitLandsGoesAfterTheKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        handler.toggleEnglish()
        type("abc", into = handler)

        dispatcher.drain()

        assertEquals("ខ្ញុំabc", textField.text)
    }

    @Test
    fun englishBackspaceBeforeTheCommitLandsDeletesFromTheCommittedKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        handler.toggleEnglish()
        handler.sendBackspace()

        dispatcher.drain()

        assertEquals("ខ្ញុ", textField.text)
    }

    @Test
    fun romanLeftByEnglishBeforeTheCommitLandsStaysAfterTheKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        type("tov", into = handler)
        handler.toggleEnglish()

        dispatcher.drain()

        assertEquals("ខ្ញុំtov", textField.text)
    }

    @Test
    fun backToKhmerBeforeTheCommitLandsComposesOnlyTheNewWord() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        type("tov", into = handler)
        handler.toggleEnglish()
        handler.toggleEnglish()
        type("ka", into = handler)

        dispatcher.drain()

        assertEquals("ខ្ញុំtovka", textField.text)
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }
        dispatcher.drain()
        assertEquals("ka", target?.roman)
    }

    // The text EN left belongs after the first commit only; the second commit's Khmer follows it.
    @Test
    fun aCommitAfterEnglishLeavesTheEarlierTextInPlace() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        type("tov", into = handler)
        handler.toggleEnglish()
        handler.toggleEnglish()
        type("ka", into = handler)
        handler.sendSpace()

        dispatcher.drain()

        val (reference, referenceField) = makeHandler()
        type("ka", into = reference)
        reference.sendSpace()
        assertEquals("ខ្ញុំtov" + referenceField.text, textField.text)
    }

    // Each commit moves only the text typed after its own place.
    @Test
    fun textEnglishLeftBetweenTwoCommitsStaysBetweenTheirKhmer() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        type("a", into = handler)
        handler.toggleEnglish()
        handler.toggleEnglish()
        type("tov", into = handler)
        handler.sendSpace()
        type("c", into = handler)
        handler.toggleEnglish()

        dispatcher.drain()

        val (reference, referenceField) = makeHandler()
        type("tov", into = reference)
        reference.sendSpace()
        assertEquals("ខ្ញុំa" + referenceField.text + "c", textField.text)
    }

    // The service builds a handler per field around one session and one session queue, so
    // the old field's reset runs before the next field's keys.
    @Test
    fun theNextFieldKeepsItsWordWhenTheOldFieldResetIsStillQueued() {
        val dispatcher = QueuedTestDispatcher()
        val session = KhmerImeSession()
        val oldField = InMemoryTextProxy()
        val old = KhmerInputHandler(oldField, session, dispatcher)
        old.focusIn()
        type("nhom", into = old)
        old.focusOut()
        val newField = InMemoryTextProxy()
        val next = KhmerInputHandler(newField, session, dispatcher)
        next.focusIn()
        type("ka", into = next)

        dispatcher.drain()

        var target: com.khmerime.input.SpellTarget? = null
        next.spellTarget { target = it }
        dispatcher.drain()
        assertEquals("ka", target?.roman)
        assertEquals("ka", newField.text)
    }

    @Test
    fun holdBackspaceMidRomanStopsAtTheStart() {
        val (handler, textField) = makeHandler()
        type("abcd", into = handler)
        repeat(2) { handler.moveCursor(-1) }

        repeat(5) { handler.backspaceHoldFired() }
        handler.backspaceHoldEnded()

        assertEquals("cd", textField.text)
        assertEquals(0, handler.romanCursor)
        handler.sendSpace()
        val (reference, referenceField) = makeHandler()
        type("cd", into = reference)
        reference.sendSpace()
        assertEquals(referenceField.text, textField.text)
    }

    @Test
    fun externalFieldChangeClearsTheCursor() {
        val (handler, textField) = makeHandler()
        type("abc", into = handler)
        handler.moveCursor(-1)

        textField.clearExternally()
        handler.externalTextDidChange()

        assertEquals(null, handler.romanCursor)
        type("ka", into = handler)
        assertEquals("ka", textField.text)
    }

    @Test
    fun slideInPhraseEditChangesNothing() {
        val (handler, textField) = makeHandler()
        type("khnhomtovkhnhom", into = handler)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }
        handler.focusSegment(0)
        handler.focusSegment(0)
        assertTrue("phrase edit is active", lastRendered?.segmentEditActive == true)
        val before = textField.text

        assertFalse(handler.moveCursor(-1))

        assertEquals(before, textField.text)
        assertEquals(null, handler.romanCursor)
    }

    // ── The app's caret follows the roman cursor ──────────────────────────────

    // The field's text with `|` at the app's caret.
    private fun fieldWithCaret(textField: InMemoryTextProxy): String =
        textField.textBeforeCursor + "|" + textField.textAfterCursor

    // The roman the session is composing, or null when nothing composes.
    private fun composingRoman(handler: KhmerInputHandler): String? {
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }
        return target?.roman
    }

    @Test
    fun slideWhileComposingMovesTheAppCaret() {
        val (handler, textField) = makeHandler()
        type("knhomtouphsar", into = handler)

        repeat(5) { assertTrue(handler.moveCursor(-1)) }

        assertEquals("knhomtou|phsar", fieldWithCaret(textField))
    }

    @Test
    fun fixALetterAtTheCaret() {
        val (handler, textField) = makeHandler()
        type("knhomtouphsar", into = handler)
        repeat(5) { handler.moveCursor(-1) }

        handler.sendBackspace()
        handler.sendChar("v")

        assertEquals("knhomtov|phsar", fieldWithCaret(textField))
        assertEquals(8, handler.romanCursor)
    }

    @Test
    fun spaceMidRomanCommitsTheWholePhrase() {
        val (handler, textField) = makeHandler()
        type("knhomtouphsar", into = handler)
        repeat(5) { handler.moveCursor(-1) }
        handler.sendBackspace()
        handler.sendChar("v")

        handler.sendSpace()

        val (reference, referenceField) = makeHandler()
        type("knhomtovphsar", into = reference)
        reference.sendSpace()
        assertEquals(fieldWithCaret(referenceField), fieldWithCaret(textField))
        assertEquals(referenceField.text + "|", fieldWithCaret(textField))
    }

    @Test
    fun returnAndLiteralKeycapMidRomanRemoveTheWholeRoman() {
        val (handler, textField) = makeHandler()
        type("abcd", into = handler)
        repeat(2) { handler.moveCursor(-1) }
        handler.sendReturn()
        assertFalse("Return left roman in ${textField.text}", textField.text.any { it in 'a'..'d' })

        val (keycap, keycapField) = makeHandler()
        type("abcd", into = keycap)
        repeat(2) { keycap.moveCursor(-1) }
        keycap.sendLiteralKeycap("។")
        assertFalse("the keycap left roman in ${keycapField.text}", keycapField.text.any { it in 'a'..'d' })
        assertTrue(fieldWithCaret(keycapField).endsWith("។|"))
    }

    @Test
    fun slideRightBackToTheEndPutsTheCaretAtTheEnd() {
        val (handler, textField) = makeHandler()
        type("abcd", into = handler)

        repeat(2) { handler.moveCursor(-1) }
        repeat(2) { assertTrue(handler.moveCursor(1)) }

        assertEquals("abcd|", fieldWithCaret(textField))
        assertEquals(null, handler.romanCursor)
        val ops = textField.ops.size
        assertFalse(handler.moveCursor(1))
        assertEquals(ops, textField.ops.size)
        assertEquals("abcd|", fieldWithCaret(textField))
    }

    @Test
    fun ownCaretMoveIsNotAnExternalChange() {
        val (handler, _) = makeHandler()
        type("abc", into = handler)
        handler.moveCursor(-1)

        handler.externalTextDidChange()

        assertEquals("abc", composingRoman(handler))
        assertEquals(2, handler.romanCursor)
    }

    @Test
    fun externalChangeMidRomanStillResets() {
        val (handler, textField) = makeHandler()
        type("abc", into = handler)
        handler.moveCursor(-1)

        textField.clearExternally()
        handler.externalTextDidChange()

        assertEquals(null, handler.romanCursor)
        assertEquals(null, composingRoman(handler))
    }

    @Test
    fun enMidRomanLeavesTheRomanWithTheCaretAtItsEnd() {
        val (handler, textField) = makeHandler()
        type("abc", into = handler)
        handler.moveCursor(-1)

        handler.toggleEnglish()

        assertEquals("abc|", fieldWithCaret(textField))
    }

    @Test
    fun phraseEditFromAMidRomanCaretPutsTheCaretAtTheEnd() {
        val (handler, textField) = makeHandler()
        type("khnhomtovkhnhom", into = handler)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }
        repeat(3) { handler.moveCursor(-1) }

        handler.focusSegment(0)
        handler.focusSegment(0)

        assertTrue("phrase edit is active", lastRendered?.segmentEditActive == true)
        assertEquals("", textField.textAfterCursor)
        assertEquals(null, handler.romanCursor)
    }

    // The next word is typed before the previous commit lands; the slide waits for it.
    @Test
    fun slideInTheNextWordBeforeTheCommitLandsDoesNothing() {
        val dispatcher = QueuedTestDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("khnhom", into = handler)
        handler.sendSpace()
        type("tov", into = handler)

        assertFalse(handler.moveCursor(-1))
        dispatcher.drain()

        assertEquals("ខ្ញុំtov|", fieldWithCaret(textField))
        assertEquals(null, handler.romanCursor)
    }

    @Test
    fun moveAtTheEndOfTheRomanReturnsFalse() {
        val (handler, _) = makeHandler()
        type("ab", into = handler)

        assertFalse(handler.moveCursor(1))
    }

    // ── Slide with nothing composed ───────────────────────────────────────────

    @Test
    fun slideWithNothingComposedMovesTheCaretOneCluster() {
        val (handler, textField) = makeHandler()
        textField.insertText("ខ្ញុំទៅ")

        assertTrue(handler.moveCursor(-1))
        assertEquals("ខ្ញុំ", textField.textBeforeCursor)
        assertTrue(handler.moveCursor(-1))
        assertEquals(0, textField.caret)
        assertFalse(handler.moveCursor(-1))
        assertTrue(handler.moveCursor(1))
        assertEquals("ខ្ញុំ", textField.textBeforeCursor)
    }

    @Test
    fun slideAfterSpaceKeepsTheUsersSpace() {
        val (handler, textField) = makeHandler()
        type("knhom", into = handler)
        handler.sendSpace()
        handler.sendSpace()

        handler.moveCursor(-1)
        handler.moveCursor(1)
        handler.sendReturn()

        assertTrue(textField.text.endsWith(" \n"))
    }

    @Test
    fun slideInEnglishModeMovesTheCaret() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()
        type("ab", into = handler)

        assertTrue(handler.moveCursor(-1))
        assertEquals("a", textField.textBeforeCursor)
    }

    @Test
    fun slideInPanelDoesNothing() {
        val (handler, textField) = makeHandler()
        textField.insertText("ក")
        handler.togglePanel()

        assertFalse(handler.moveCursor(-1))
        assertEquals("ក", textField.textBeforeCursor)

        type("ab", into = handler)
        assertFalse(handler.moveCursor(-1))
    }

    // ── Segment editing ───────────────────────────────────────────────────────

    @Test
    fun focusSegmentOnMultiSegmentPhraseTriggersRender() {
        val (handler, _) = makeHandler()
        type("khnhomtov", into = handler)
        var renderCount = 0
        handler.onRender = { _ -> renderCount++ }

        handler.focusSegment(0)

        assertEquals("focusSegment must call onRender", 1, renderCount)
    }

    @Test
    fun focusSegmentOutOfRangeIsNoOp() {
        val (handler, _) = makeHandler()
        type("khnhomtov", into = handler)
        var renderCount = 0
        handler.onRender = { _ -> renderCount++ }

        handler.focusSegment(99)

        assertEquals("out-of-range focusSegment must not trigger render", 0, renderCount)
    }

    @Test
    fun focusSegmentTwiceOnSameIndexEntersEditMode() {
        val (handler, _) = makeHandler()
        type("khnhomtov", into = handler)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }

        handler.focusSegment(0)
        handler.focusSegment(0)

        assertTrue(
            "calling focusSegment twice on same index must produce segmentEditActive=true at some point",
            lastRendered?.segmentEditActive == true,
        )
    }

    // Typing in Segment Edit Mode rewrites that segment inside the composition, so the
    // roman in the field must be the session's whole roman, not the old roman with the
    // new keys appended at the end ("khnhomtov" + "sok" -> "khnhomtovsok").
    @Test
    fun typingInSegmentEditModeRewritesTheSegmentInTheField() {
        val (handler, textField) = makeHandler()
        type("khnhomtov", into = handler)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }
        handler.focusSegment(0)
        handler.focusSegment(0)
        val sibling = lastRendered!!.segments[1].input

        type("sok", into = handler)

        val state = lastRendered!!
        assertTrue("still editing the segment", state.segmentEditActive)
        assertEquals("sok", state.segments[0].input)
        assertEquals("sok$sibling", textField.text)
    }

    @Test
    fun backspaceInSegmentEditModeDeletesFromTheEditedSegmentInTheField() {
        val (handler, textField) = makeHandler()
        type("khnhomtov", into = handler)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }
        handler.focusSegment(0)
        handler.focusSegment(0)
        val segments = lastRendered!!.segments
        val edited = segments[0].input
        val sibling = segments[1].input

        handler.sendBackspace()

        assertEquals(edited.dropLast(1), lastRendered!!.segments[0].input)
        assertEquals(edited.dropLast(1) + sibling, textField.text)
    }

    @Test
    fun enterAfterSegmentEditLeavesOnlyTheKhmerInTheField() {
        val (handler, textField) = makeHandler()
        type("khnhomtov", into = handler)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }
        handler.focusSegment(0)
        handler.focusSegment(0)
        type("sok", into = handler)
        val khmer = lastRendered!!.segments.joinToString("") { it.output }

        handler.sendReturn()

        assertEquals(khmer, textField.text)
    }

    @Test
    fun focusSegmentNavigatesBetweenSegmentsWithoutEnteringEditMode() {
        val (handler, _) = makeHandler()
        type("khnhomtov", into = handler)
        handler.focusSegment(0)
        var lastRendered: KhmerRenderState? = null
        handler.onRender = { state -> lastRendered = state }

        handler.focusSegment(1)

        assertNotNull("focusSegment(1) must trigger render", lastRendered)
        assertFalse(
            "navigating to a different segment must not enter edit mode",
            lastRendered?.segmentEditActive == true,
        )
    }

    // ── English mode ──────────────────────────────────────────────────────────

    @Test
    fun toggleEnglishSwitchesToEnglishMode() {
        val (handler, _) = makeHandler()

        handler.toggleEnglish()

        assertEquals(
            "toggleEnglish must switch to English mode",
            KeyboardState.English,
            handler.keyboardState,
        )
    }

    @Test
    fun toggleEnglishTwiceReturnsToQwerty() {
        val (handler, _) = makeHandler()

        handler.toggleEnglish()
        handler.toggleEnglish()

        assertEquals(
            "second toggleEnglish must return to Qwerty",
            KeyboardState.Qwerty,
            handler.keyboardState,
        )
    }

    @Test
    fun typingInEnglishModeInsertsCharactersDirectlyWithoutRomanization() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()

        type("nhom", into = handler)

        assertEquals(
            "chars in English mode must go directly to field, not be romanized",
            "nhom",
            textField.text,
        )
    }

    @Test
    fun backspaceInEnglishModeDeletesDirectly() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()
        type("ab", into = handler)

        handler.sendBackspace()

        assertEquals(
            "backspace in English mode must delete one char from field",
            "a",
            textField.text,
        )
    }

    @Test
    fun spaceInEnglishModeInsertsSpaceDirectly() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()
        type("hi", into = handler)

        handler.sendSpace()

        assertEquals(
            "space in English mode must insert space without Khmer commit",
            "hi ",
            textField.text,
        )
    }

    @Test
    fun returnInEnglishModeInsertsNewlineDirectly() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()

        handler.sendReturn()

        assertEquals(
            "return in English mode must insert newline directly",
            "\n",
            textField.text,
        )
    }

    @Test
    fun enteringEnglishModeWithPendingRomanLeavesTextInField() {
        val (handler, textField) = makeHandler()
        type("in", into = handler)
        val textBeforeToggle = textField.text

        handler.toggleEnglish()

        assertEquals(
            "entering English mode must leave existing text untouched",
            textBeforeToggle,
            textField.text,
        )
        assertEquals(KeyboardState.English, handler.keyboardState)
    }

    @Test
    fun exitingEnglishModeKeepsTextInField() {
        val (handler, textField) = makeHandler()
        handler.toggleEnglish()
        type("invite", into = handler)
        val textBeforeExit = textField.text

        handler.toggleEnglish()

        assertEquals(
            "exiting English mode must leave existing text untouched",
            textBeforeExit,
            textField.text,
        )
        assertEquals(KeyboardState.Qwerty, handler.keyboardState)
    }

    @Test
    fun returnWithCompositionCommitsKhmerText() {
        val (handler, textField) = makeHandler()
        type("nhom", into = handler)

        handler.sendReturn()

        assertFalse("text field must have committed text", textField.text.isEmpty())
        assertFalse("committed text must not be roman", textField.text.contains("nhom"))
        val isKhmer = textField.text.all { it.code in 0x1780..0x17FF }
        assertTrue(
            "committed text must be Khmer Unicode; got '${textField.text}'",
            isKhmer,
        )
    }

    // ── Preedit word tap (roman) ──────────────────────────────────────────────
    // A single word has no segments, so tapping the word shown in the preedit
    // commits the selected candidate directly (ADR-0012). The Suggestion Bar
    // stays select-only, so a different spelling can be chosen first.

    @Test
    fun tappingSingleWordInPreeditCommitsKhmer() {
        val (handler, textField) = makeHandler()
        type("nhom", into = handler)

        handler.focusSegment(0)

        assertFalse("single-word preedit tap must commit", textField.text.isEmpty())
        assertFalse("committed text must not stay roman", textField.text.contains("nhom"))
        assertTrue(
            "preedit tap must commit Khmer; got '${textField.text}'",
            textField.text.all { it.code in 0x1780..0x17FF },
        )
    }

    @Test
    fun suggestionBarTapOnSingleWordSelectsWithoutCommitting() {
        val (handler, textField) = makeHandler()
        type("nhom", into = handler)

        handler.selectCandidate(1)

        assertEquals(
            "a single-word Suggestion Bar tap must only select, not commit",
            "nhom",
            textField.text,
        )
    }

    // ── Deferred decode ─────────────────────────────────────────────────────────

    @Test
    fun typingSignalsPendingDecodeUntilPause() {
        val dispatcher = RecordingDispatcher()
        val (handler, _) = makeHandler(dispatcher)
        var pendingRomans = mutableListOf<String>()
        var lastCandidates: List<String> = emptyList()
        handler.onPendingDecode = { roman -> pendingRomans.add(roman) }
        handler.onRender = { state -> lastCandidates = state.candidates }

        // Type fast: each key reports the growing roman and does NOT
        // decode candidates yet — the delayed recompute is captured, not run.
        type("nhom", into = handler)
        assertEquals(
            "every keystroke reports its live roman while suggestions stay in place",
            listOf("n", "nh", "nho", "nhom"), pendingRomans,
        )
        assertTrue("no candidates are decoded while typing", lastCandidates.isEmpty())

        // Typing pauses → the debounced decode fires once → real candidates appear.
        dispatcher.runPendingDelayed()
        assertTrue("the deferred decode produces real candidates on pause", lastCandidates.isNotEmpty())
    }

    @Test
    fun fastTypingDecodesOnlyOnceOnPauseNotPerKey() {
        val dispatcher = RecordingDispatcher()
        val (handler, _) = makeHandler(dispatcher)
        var renders = 0
        handler.onRender = { renders++ }

        type("nhom", into = handler)
        assertEquals("no decode/render happens during fast typing", 0, renders)

        dispatcher.runPendingDelayed()
        assertEquals("exactly one decode/render lands on pause", 1, renders)
    }

    @Test
    fun nextKeyDownCancelsDecodeBeforeItCanMoveTheKeyboard() {
        val dispatcher = RecordingDispatcher()
        val (handler, _) = makeHandler(dispatcher)
        var renders = 0
        handler.onRender = { renders++ }

        handler.sendChar("b")
        handler.keyTouchBegan()
        dispatcher.runPendingDelayed()

        assertEquals(
            "a decode scheduled by the previous key must not render while the next key is held",
            0,
            renders,
        )

        handler.sendChar("e")
        dispatcher.runPendingDelayed()
        assertEquals("the latest word still decodes after typing pauses", 1, renders)
    }

    // ── Single-keycap flicker ("123" layout) ───────────────────────────────────

    // A standalone digit auto-commits to its Khmer numeral (1 -> ១). It must NOT be inserted
    // optimistically as the raw key first: doing so paints the Latin "1", then deletes it and
    // inserts "១" — a visible glyph-swap flicker. The op sequence must be a single insert(១).
    @Test
    fun standaloneDigitDoesNotFlickerRawKey() {
        val (handler, textField) = makeHandler()

        handler.sendChar("1")

        assertEquals("standalone digit must insert its Khmer form once, no raw-key flash", listOf("insert(១)"), textField.ops)
        assertEquals("១", textField.text)
    }

    // A digit typed mid-composition is part of the roman buffer, not a standalone auto-commit,
    // so it must still be inserted optimistically like any composing key (unchanged behavior).
    @Test
    fun digitMidCompositionStillInsertsOptimistically() {
        val (handler, textField) = makeHandler()

        type("kh", into = handler)
        textField.ops.clear()
        handler.sendChar("1")

        assertEquals("mid-composition digit is optimistically inserted", listOf("insert(1)"), textField.ops)
    }

    // ── Personal words: ✎ spell and save ───────────────────────────────────────

    @Test
    fun spellTargetIsTheWholeCompositionWhileComposing() {
        val (handler, _) = makeHandler()
        type("meyli", into = handler)

        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }

        assertEquals("meyli", target?.roman)
        assertEquals(null, target?.segmentIndex)
        assertTrue("the guess is prefilled", target?.initial?.isNotEmpty() == true)
    }

    @Test
    fun spellTargetIsNullWhenIdle() {
        val (handler, _) = makeHandler()
        var called = false
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { called = true; target = it }
        assertTrue(called)
        assertEquals(null, target)
    }

    // English shows the tool pill (with the globe) between words and suggestions while a word
    // is typed; the handler says which.
    @Test
    fun typingEnglishWordIsTrueOnlyWhileAWordIsTyped() {
        val (handler, _) = makeHandler()
        handler.toggleEnglish()
        assertFalse(handler.isTypingEnglishWord)

        type("he", into = handler)
        assertTrue(handler.isTypingEnglishWord)

        handler.sendSpace()
        assertFalse(handler.isTypingEnglishWord)
    }

    // Holding a Phrase Wheel card commits that phrase in one step: no Space/Enter needed.
    @Test
    fun commitPhrasePutsThatPhraseInAtOnce() {
        val (handler, textField) = makeHandler()
        var last = KhmerRenderState()
        handler.onRender = { last = it }
        type("khnhomtov", into = handler)
        val phrases = last.phraseCandidates.map { it.text }
        assertTrue("needs an alternative phrase; got $phrases", phrases.size >= 2)
        val index = phrases.size - 1

        handler.commitPhrase(index)

        assertEquals("the held phrase, and nothing else, goes in", phrases[index], textField.text)
    }

    @Test
    fun savingASpelledWordCommitsItAndRanksItFirstNextTime() {
        val (handler, textField) = makeHandler()
        var last = KhmerRenderState()
        handler.onRender = { last = it }
        type("meyli", into = handler)
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }

        handler.finishSpell(target!!, "ម៉ីលិ", personalWordsTsv = "meyli\tម៉ីលិ\n")

        assertEquals("Save replaces the roman with the spelled word", "ម៉ីលិ", textField.text)

        handler.sendSpace()
        type("meyli", into = handler)
        assertEquals("ម៉ីលិ", last.phraseCandidates.firstOrNull()?.text)
        assertTrue("the saved word carries ★", last.phraseCandidates.first().personal)

        handler.sendSpace()
        assertEquals("ម៉ីលិ ម៉ីលិ", textField.text)
    }

    @Test
    fun spellingATappedSegmentKeepsThePhraseComposing() {
        val (handler, textField) = makeHandler()
        var last = KhmerRenderState()
        handler.onRender = { last = it }
        type("khnhomtov", into = handler)
        // Second tap on a focused segment enters Segment Edit Mode.
        handler.focusSegment(1)
        handler.focusSegment(1)
        assertTrue(last.segmentEditActive)
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }
        assertEquals(1, target?.segmentIndex)
        assertEquals("tov", target?.roman)

        handler.finishSpell(target!!, "ទៅៗ", personalWordsTsv = "tov\tទៅៗ\n")

        assertFalse("Segment Edit Mode ends", last.segmentEditActive)
        assertEquals("ទៅៗ", last.segments[1].output)
        assertEquals("the phrase is still composing", "khnhomtov", textField.text)
    }

    // ADR-0012: a single word commits on tap. A saved word for the whole composition is a single
    // word (no segments), even where the roman would otherwise split into several words.
    @Test
    fun tappingASavedSingleWordCommitsIt() {
        val (handler, textField) = makeHandler()
        var last = KhmerRenderState()
        handler.onRender = { last = it }
        handler.setPersonalWords("khnhomtov\tខ្ញុំទៅ\n")
        type("khnhomtov", into = handler)
        assertTrue("drawn as one word, not as segments", last.segments.isEmpty())

        handler.focusSegment(0)

        assertFalse("a tap never opens Segment Edit Mode on it", last.segmentEditActive)
        assertEquals("ខ្ញុំទៅ", textField.text)
    }

    // A first tap only highlights a segment; ✎ then spells that segment, not the whole phrase.
    @Test
    fun spellTargetIsTheSegmentTappedOnce() {
        val (handler, _) = makeHandler()
        type("khnhomtov", into = handler)
        handler.focusSegment(1)

        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { target = it }

        assertEquals(1, target?.segmentIndex)
        assertEquals("tov", target?.roman)
    }

    // Session work runs inline; main-thread work waits in a queue until drain(), like a real
    // Looper that has not run yet.
    private class DeferredMainDispatcher : KhmerDispatcher {
        var deferMain = false
        private val queue = ArrayDeque<() -> Unit>()
        override fun onSession(work: () -> Unit) = work()
        override fun onMain(work: () -> Unit) {
            if (deferMain) queue.addLast(work) else work()
        }
        override fun afterDelay(millis: Long, work: () -> Unit): com.khmerime.input.Cancellable {
            work()
            return com.khmerime.input.Cancellable {}
        }
        fun drain() {
            while (queue.isNotEmpty()) queue.removeFirst()()
        }
    }

    @Test
    fun spellTargetIsDroppedWhenTheFieldWasClearedBeforeItArrived() {
        val dispatcher = DeferredMainDispatcher()
        val (handler, textField) = makeHandler(dispatcher)
        type("meyli", into = handler)

        dispatcher.deferMain = true
        var called = false
        var target: com.khmerime.input.SpellTarget? = null
        handler.spellTarget { called = true; target = it }
        textField.clearExternally()
        handler.externalTextDidChange()
        dispatcher.drain()

        assertTrue(called)
        assertEquals("nothing is composing any more, so ✎ opens nothing", null, target)
    }

    // ── Next-word row ─────────────────────────────────────────────────────────

    private class RowHandler(
        val handler: KhmerInputHandler,
        val textField: InMemoryTextProxy,
        val session: KhmerImeSession,
        val rows: MutableList<NextWordRow>,
    )

    private fun rowHandler(session: KhmerImeSession = KhmerImeSession()): RowHandler {
        val (handler, textField) = makeHandler(session = session)
        val rows = mutableListOf<NextWordRow>()
        handler.onNextWordRow = { rows.add(it) }
        return RowHandler(handler, textField, session, rows)
    }

    @Test
    fun commit_emitsNextWordRow_forCommittedWord() {
        val h = rowHandler()
        type("khnhom", into = h.handler)

        h.handler.sendSpace()

        val row = h.rows.last()
        assertEquals(NextWordKind.Next, row.kind)
        assertTrue("row after ខ្ញុំ: ${row.items}", row.items.any { it.text == "ចង់" })
    }

    // Khmer is written without spaces between words: Space while a word is typed commits it and
    // adds nothing; Space with nothing typed types a real space.
    @Test
    fun spaceWhileComposing_commitsTheKhmerWithNoSpace() {
        val (handler, textField) = makeHandler()
        type("khnhom", into = handler)

        handler.sendSpace()

        assertEquals("ខ្ញុំ", textField.text)
    }

    @Test
    fun spaceWithNothingTyped_typesARealSpace() {
        val (handler, textField) = makeHandler()
        type("khnhom", into = handler)
        handler.sendSpace()

        handler.sendSpace()

        assertEquals("ខ្ញុំ ", textField.text)
    }

    // A space the user typed stays when a prediction goes in after it.
    @Test
    fun acceptPrediction_afterATypedSpace_keepsTheSpace() {
        val h = rowHandler()
        type("khnhom", into = h.handler)
        h.handler.sendSpace()
        h.handler.sendSpace()

        h.handler.acceptPrediction("ទៅ")

        assertEquals("ខ្ញុំ ទៅ", h.textField.text)
    }

    @Test
    fun acceptPrediction_afterSpaceCommit_joinsWithoutSpace() {
        val h = rowHandler()
        type("khnhom", into = h.handler)
        h.handler.sendSpace()
        val rowsBefore = h.rows.size

        h.handler.acceptPrediction("ទៅ")

        assertEquals("ខ្ញុំទៅ", h.textField.text)
        assertTrue("accepting emits the row after the word", h.rows.size > rowsBefore)
    }

    @Test
    fun acceptPrediction_queuedBehindCommit_landsAfterTheCommittedWord() {
        val dispatcher = QueuedTestDispatcher()
        val session = KhmerImeSession()
        val (handler, textField) = makeHandler(dispatcher, session)
        dispatcher.drain()
        type("khnhom", into = handler)

        handler.sendSpace()
        handler.acceptPrediction("ទៅ")
        dispatcher.drain()

        assertEquals("ខ្ញុំទៅ", textField.text)
    }

    @Test
    fun spaceWhilePredictionsShow_typesSpace() {
        val h = rowHandler()
        type("khnhom", into = h.handler)
        h.handler.sendSpace()

        h.handler.sendSpace()

        assertTrue("Space types a space: '${h.textField.text}'", h.textField.text.endsWith(" "))
        assertEquals("no prediction goes in", "ខ្ញុំ", h.textField.text.trimEnd())

        h.handler.sendReturn()

        assertTrue("Enter types a newline: '${h.textField.text}'", h.textField.text.endsWith("\n"))
    }

    @Test
    fun committedAndAcceptedWords_areLearned() {
        val h = rowHandler()
        type("khnhom", into = h.handler)
        h.handler.sendSpace()

        h.handler.acceptPrediction("ទៅ")

        assertTrue(h.session.learnedWordsTsv(), h.session.learnedWordsTsv().contains("\tទៅ\t"))
    }

    @Test
    fun passwordField_commit_learnsNothing() {
        val h = rowHandler()
        h.handler.setLearningEnabled(false)
        type("khnhom", into = h.handler)
        h.handler.sendSpace()

        h.handler.acceptPrediction("ទៅ")

        assertEquals("", h.session.learnedWordsTsv())
    }

    @Test
    fun caretMovedAfterWord_refreshesRowForThatWord() {
        val h = rowHandler()
        h.textField.insertText("សួស្តីខ្ញុំ")
        h.rows.clear()

        h.handler.externalTextDidChange()

        assertEquals(NextWordKind.Next, h.rows.last().kind)
    }

    @Test
    fun emptyField_focus_emitsWaysToStart() {
        val h = rowHandler()

        h.handler.focusIn()

        assertEquals(NextWordKind.Start, h.rows.last().kind)
    }

    @Test
    fun modelModeSwitch_keepsLearnedPairs() {
        val session = KhmerImeSession()
        val learned = "p\tខ្ញុំ\tទៅ\t3\n"
        session.setLearnedWords(learned)
        session.setLearningEnabled(false)

        session.setModelMode(true)

        assertEquals("the rebuilt session keeps the learned pairs", learned, session.learnedWordsTsv())
        val h = rowHandler(session)
        type("khnhom", into = h.handler)
        h.handler.sendSpace()
        assertEquals("the rebuilt session keeps learning off", learned, session.learnedWordsTsv())
    }

    @Test
    fun forgetLearned_dropsThePairFromTheRow_andUndoPutsItBack() {
        val session = KhmerImeSession()
        session.setLearnedWords("p\tខ្ញុំ\tចង់\t3\n")
        val h = rowHandler(session)
        type("khnhom", into = h.handler)
        h.handler.sendSpace()
        assertTrue("learned before: ${h.rows.last().items}", h.rows.last().items.any { it.text == "ចង់" && it.learned })

        var undo: (() -> Unit)? = null
        h.handler.forgetLearned("ចង់") { undo = it }

        assertFalse("forgotten: ${h.rows.last().items}", h.rows.last().items.any { it.text == "ចង់" && it.learned })
        assertFalse(session.learnedWordsTsv(), session.learnedWordsTsv().contains("p\tខ្ញុំ\tចង់"))

        undo!!()

        assertTrue("restored: ${h.rows.last().items}", h.rows.last().items.any { it.text == "ចង់" && it.learned })
        assertTrue(session.learnedWordsTsv(), session.learnedWordsTsv().contains("p\tខ្ញុំ\tចង់"))
    }

    @Test
    fun forgetLearned_whenNothingIsLearnedThere_reportsNull() {
        val session = KhmerImeSession()
        session.setLearnedWords("p\tខ្ញុំ\tចង់\t3\n")
        val h = rowHandler(session)
        type("khnhom", into = h.handler)
        h.handler.sendSpace()
        var reported = false
        var undo: (() -> Unit)? = {}

        h.handler.forgetLearned("not a learned word") { reported = true; undo = it }

        assertTrue(reported)
        assertEquals(null, undo)
    }
}
