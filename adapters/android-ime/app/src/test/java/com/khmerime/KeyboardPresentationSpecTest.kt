package com.khmerime

import com.khmerime.input.KhmerPhraseCandidate
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.KhmerSegmentEntry
import com.khmerime.input.KeyboardState
import com.khmerime.input.ShiftState
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.KeyboardLayer
import com.khmerime.layout.KeyboardLayerSpec
import com.khmerime.layout.KeyboardPresentationSpec
import com.khmerime.layout.KeyRedraw
import com.khmerime.layout.ShownKeys
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardPresentationSpecTest {
    @Test
    fun suggestCharacterCandidatesStayInSuggestionBarWithoutReplacingQwertyLayout() {
        val state = KhmerRenderState(
            candidates = listOf("ក", "ខ"),
            preedit = "k",
        )

        assertEquals(
            "Suggest Character suggestions must show mapped Khmer candidates",
            listOf("ក", "ខ"),
            KeyboardPresentationSpec.suggestionCandidates(state),
        )
        assertEquals(
            "Suggest Character is direct character picking, not roman composition",
            "",
            KeyboardPresentationSpec.preeditText(KeyboardState.SuggestCharacter, state),
        )
        assertFalse(
            "Suggest Character render state must not replace the QWERTY keyboard layer",
            KeyboardPresentationSpec.renderStateReplacesKeyboardLayer(KeyboardState.SuggestCharacter),
        )
        assertEquals(
            "Suggest Character mode keeps the default QWERTY keyboard layout",
            KeyboardLayer.Qwerty,
            KeyboardPresentationSpec.keyboardLayerForState(KeyboardState.SuggestCharacter),
        )
        assertFalse(
            "Android does not replace the keyboard layer with candidate panels",
            KeyboardPresentationSpec.renderStateReplacesKeyboardLayer(KeyboardState.Panel),
        )
    }

    @Test
    fun toggleIsActiveWhenKeyIsPanelAndStateIsSuggestCharacter() {
        val key = KeyboardKey("✦", KeyboardKeyAction.TogglePanel)
        assertTrue(
            "✦ key must be active when state is SuggestCharacter",
            KeyboardPresentationSpec.isToggleActive(key, KeyboardState.SuggestCharacter),
        )
    }

    @Test
    fun toggleIsInactiveWhenStateIsQwerty() {
        val key = KeyboardKey("✦", KeyboardKeyAction.TogglePanel)
        assertFalse(
            "✦ key must be inactive when state is Qwerty",
            KeyboardPresentationSpec.isToggleActive(key, KeyboardState.Qwerty),
        )
    }

    @Test
    fun nonToggleKeyIsNeverActive() {
        val key = KeyboardKey("A", KeyboardKeyAction.Insert, "a")
        assertFalse(
            "non-TogglePanel key must never report active",
            KeyboardPresentationSpec.isToggleActive(key, KeyboardState.SuggestCharacter),
        )
    }

    // ── Strip display logic ────────────────────────────────────────────────────

    private fun seg(input: String, output: String, focused: Boolean = false) =
        KhmerSegmentEntry(output = output, input = input, focused = focused)

    @Test
    fun romanRowTextShowsRomanBufferWhenNoSegments() {
        val state = KhmerRenderState(candidates = listOf("ខ្ញុំ"), preedit = "nhom")
        assertEquals(
            "roman row must show romanBuffer when no segments",
            "nhom",
            KeyboardPresentationSpec.romanRowText(state, romanBuffer = "nhom"),
        )
    }

    @Test
    fun romanRowTextShowsJoinedInputsWhenSegmentsPresent() {
        val state = KhmerRenderState(
            segments = listOf(seg("nhom", "ខ្ញុំ"), seg("ttov", "ទៅ")),
        )
        assertEquals(
            "roman row must join segment inputs with ·",
            "nhom · ttov",
            KeyboardPresentationSpec.romanRowText(state, romanBuffer = ""),
        )
    }

    @Test
    fun romanRowTextShowsEditIndicatorWhenSegmentEditActive() {
        val state = KhmerRenderState(
            segments = listOf(seg("nhom", "ខ្ញុំ"), seg("ttov", "ទៅ")),
            segmentEditActive = true,
            segmentEditIndex = 1,
        )
        assertEquals(
            "roman row must show ✏ with bracket around edited segment",
            "✏ nhom · [ttov]",
            KeyboardPresentationSpec.romanRowText(state, romanBuffer = ""),
        )
    }

    @Test
    fun segmentKhmerTextsReturnsEmptyListWhenNoSegments() {
        val state = KhmerRenderState(candidates = listOf("ខ្ញុំ"), selectedIndex = 0)
        assertTrue(
            "segmentKhmerTexts must return empty list when no segments",
            KeyboardPresentationSpec.segmentKhmerTexts(state).isEmpty(),
        )
    }

    @Test
    fun segmentKhmerTextsReturnsOutputsPerSegment() {
        val state = KhmerRenderState(
            segments = listOf(seg("nhom", "ខ្ញុំ"), seg("ttov", "ទៅ")),
        )
        assertEquals(
            "segmentKhmerTexts must return one Khmer string per segment",
            listOf("ខ្ញុំ", "ទៅ"),
            KeyboardPresentationSpec.segmentKhmerTexts(state),
        )
    }

    @Test
    fun focusedSegmentIndexReturnsNullWhenNoSegments() {
        val state = KhmerRenderState()
        assertNull(
            "focusedSegmentIndex must be null when there are no segments",
            KeyboardPresentationSpec.focusedSegmentIndex(state),
        )
    }

    @Test
    fun focusedSegmentIndexReturnsIndexFromState() {
        val state = KhmerRenderState(
            segments = listOf(seg("nhom", "ខ្ញុំ"), seg("ttov", "ទៅ")),
            focusedSegmentIndex = 1,
        )
        assertEquals(
            "focusedSegmentIndex must reflect state.focusedSegmentIndex",
            1 as Int?,
            KeyboardPresentationSpec.focusedSegmentIndex(state),
        )
    }

    @Test
    fun preeditIsEmptyInEnglishMode() {
        val state = KhmerRenderState(candidates = emptyList(), preedit = "hi")
        assertEquals(
            "preedit must be empty in English mode",
            "",
            KeyboardPresentationSpec.preeditText(KeyboardState.English, state),
        )
    }

    @Test
    fun englishToggleIsActiveWhenStateIsEnglish() {
        val key = KeyboardKey("En", KeyboardKeyAction.ToggleEnglish)
        assertTrue(
            "En key must be active when state is English",
            KeyboardPresentationSpec.isKeyActive(key, KeyboardState.English),
        )
    }

    @Test
    fun englishToggleIsInactiveWhenStateIsQwerty() {
        val key = KeyboardKey("En", KeyboardKeyAction.ToggleEnglish)
        assertFalse(
            "En key must be inactive when state is Qwerty",
            KeyboardPresentationSpec.isKeyActive(key, KeyboardState.Qwerty),
        )
    }

    // While a word is typed En rests (dimmed) and cannot fire, like ✦; every other key works.
    @Test
    fun englishToggleRestsWhileComposing() {
        val en = KeyboardKey("En", KeyboardKeyAction.ToggleEnglish)
        assertTrue(KeyboardPresentationSpec.isKeyResting(en, composing = true))
        assertFalse(KeyboardPresentationSpec.isKeyResting(en, composing = false))
    }

    // 123 rests too, so a slip from Z or C cannot switch the layer mid-word.
    @Test
    fun numberKeyRestsWhileComposing() {
        val numbers = KeyboardKey("123", KeyboardKeyAction.SwitchToNumeric)
        assertTrue(KeyboardPresentationSpec.isKeyResting(numbers, composing = true))
        assertFalse(KeyboardPresentationSpec.isKeyResting(numbers, composing = false))
    }

    // ☺ sits next to 123, so it rests while a word is typed too.
    @Test
    fun emojiKeyRestsWhileComposing() {
        val emoji = KeyboardKey("Emoji", KeyboardKeyAction.Emoji)
        assertTrue(KeyboardPresentationSpec.isKeyResting(emoji, composing = true))
        assertFalse(KeyboardPresentationSpec.isKeyResting(emoji, composing = false))
    }

    @Test
    fun otherKeysNeverRestWhileComposing() {
        val resting = setOf(KeyboardKeyAction.ToggleEnglish, KeyboardKeyAction.SwitchToNumeric, KeyboardKeyAction.Emoji)
        for (layer in KeyboardLayer.values()) {
            KeyboardLayerSpec.rows(layer, null).flatten()
                .filter { it.action !in resting }
                .forEach { assertFalse(it.label, KeyboardPresentationSpec.isKeyResting(it, composing = true)) }
        }
    }

    @Test
    fun panelToggleIsActiveViaIsKeyActiveWhenStateIsSuggestCharacter() {
        val key = KeyboardKey("✦", KeyboardKeyAction.TogglePanel)
        assertTrue(
            "✦ key must be active via isKeyActive when state is SuggestCharacter",
            KeyboardPresentationSpec.isKeyActive(key, KeyboardState.SuggestCharacter),
        )
    }

    @Test
    fun shiftKeyLightsUpWhileShiftIsOn() {
        val key = KeyboardKey("⇧", KeyboardKeyAction.Shift)
        assertFalse(KeyboardPresentationSpec.isKeyActive(key, KeyboardState.English, ShiftState.Off))
        assertTrue(KeyboardPresentationSpec.isKeyActive(key, KeyboardState.English, ShiftState.Once))
        assertTrue(KeyboardPresentationSpec.isKeyActive(key, KeyboardState.English, ShiftState.Locked))
    }

    @Test
    fun englishModeLayoutCarriesShiftStateOthersDoNot() {
        assertEquals(ShiftState.Once,
            KeyboardPresentationSpec.layoutShift(KeyboardState.English, ShiftState.Once))
        assertNull(KeyboardPresentationSpec.layoutShift(KeyboardState.Qwerty, ShiftState.Once))
        assertNull(KeyboardPresentationSpec.layoutShift(KeyboardState.SuggestCharacter, ShiftState.Off))
    }

    @Test
    fun insertKeyIsNeverActiveViaIsKeyActive() {
        val key = KeyboardKey("A", KeyboardKeyAction.Insert, "a")
        assertFalse(
            "Insert key must never be active",
            KeyboardPresentationSpec.isKeyActive(key, KeyboardState.English),
        )
    }

    @Test
    fun selectedCandidateIndexReturnsNullWhenNoneSelected() {
        val state = KhmerRenderState(candidates = listOf("ក", "ខ"), selectedIndex = null)
        assertNull(
            "selectedCandidateIndex must be null when session has no selection",
            KeyboardPresentationSpec.selectedCandidateIndex(KeyboardState.Qwerty, state),
        )
    }

    @Test
    fun selectedCandidateIndexReturnsIntFromState() {
        val state = KhmerRenderState(candidates = listOf("ក", "ខ"), selectedIndex = 1)
        assertEquals(
            "selectedCandidateIndex must reflect session selectedIndex",
            1 as Int?,
            KeyboardPresentationSpec.selectedCandidateIndex(KeyboardState.Qwerty, state),
        )
    }

    @Test
    fun selectedCandidateIndexZeroIsDistinctFromNull() {
        val state = KhmerRenderState(candidates = listOf("ក", "ខ"), selectedIndex = 0)
        assertEquals(
            "selectedIndex 0 must return 0, not null",
            0 as Int?,
            KeyboardPresentationSpec.selectedCandidateIndex(KeyboardState.Qwerty, state),
        )
    }

    @Test
    fun selectedCandidateIndexIsNullInSuggestCharacterEvenWhenSessionSelectsZero() {
        // Suggest Character is tap-based: the Rust session reports selectedIndex 0,
        // but Android must not highlight a default chip (parity with iOS CharPick).
        val state = KhmerRenderState(candidates = listOf("ក", "ខ"), selectedIndex = 0)
        assertNull(
            "Suggest Character must not highlight any candidate",
            KeyboardPresentationSpec.selectedCandidateIndex(KeyboardState.SuggestCharacter, state),
        )
    }

    // ── Coeng Form display label (parity with iOS CandidateDisplayText) ──────────

    @Test
    fun candidateDisplayLabelPrefixesDottedCircleForCoengForm() {
        // "្ក" = coeng sign + ka; the coeng sign is invisible on its own,
        // so the display prefixes a dotted circle (U+25CC) as a visible base.
        assertEquals(
            "Coeng Form must display with a dotted-circle base",
            "◌្ក",
            KeyboardPresentationSpec.candidateDisplayLabel("្ក"),
        )
    }

    @Test
    fun candidateDisplayLabelLeavesNonCoengCandidateUnchanged() {
        assertEquals(
            "non-coeng candidates display exactly as-is",
            "ក",
            KeyboardPresentationSpec.candidateDisplayLabel("ក"),
        )
    }

    @Test
    fun candidateDisplayLabelLeavesEmptyCandidateUnchanged() {
        assertEquals(
            "empty candidate must not gain a dotted circle",
            "",
            KeyboardPresentationSpec.candidateDisplayLabel(""),
        )
    }

    // ── Phrase Wheel (ADR-0015) ──────────────────────────────────────────────

    @Test
    fun phraseAlternativesExcludeTheSelectedPhrase() {
        val state = KhmerRenderState(
            phraseCandidates = listOf(
                KhmerPhraseCandidate("ខ្ញុំទៅសាលា"),
                KhmerPhraseCandidate("ខ្ញុំទៅសាលារៀន"),
                KhmerPhraseCandidate("ខ្ញុំទៅ"),
            ),
            selectedPhraseIndex = 1,
        )

        val alternatives = KeyboardPresentationSpec.phraseAlternatives(state)

        assertEquals("keeps original indices for tap → selectPhrase", listOf(0, 2), alternatives.map { it.index })
        assertEquals(listOf("ខ្ញុំទៅសាលា", "ខ្ញុំទៅ"), alternatives.map { it.text })
    }

    @Test
    fun oneReadingCollapsesTheCandidateRowToStripOnly() {
        val state = KhmerRenderState(
            phraseCandidates = listOf(KhmerPhraseCandidate("ខ្ញុំ")),
            preedit = "khnhom",
        )

        assertTrue("one reading → no alternatives", KeyboardPresentationSpec.phraseAlternatives(state).isEmpty())
    }

    @Test
    fun multipleReadingsReserveTheStripAndCandidateRow() {
        val state = KhmerRenderState(
            phraseCandidates = listOf(KhmerPhraseCandidate("ខ្ញុំ"), KhmerPhraseCandidate("ខ្ញំ")),
            preedit = "khnhom",
        )

        assertEquals(1, KeyboardPresentationSpec.phraseAlternatives(state).size)
    }

    @Test
    fun personalFlagsReachTheChips() {
        val state = KhmerRenderState(
            candidates = listOf("ម៉ីលិ", "ម៉ែលី"),
            candidatePersonal = listOf(true, false),
            phraseCandidates = listOf(
                KhmerPhraseCandidate(text = "ម៉ែលី"),
                KhmerPhraseCandidate(text = "ម៉ីលិ", personal = true),
            ),
            selectedPhraseIndex = 0,
        )
        assertTrue(KeyboardPresentationSpec.isPersonalCandidate(state, 0))
        assertFalse(KeyboardPresentationSpec.isPersonalCandidate(state, 1))
        assertFalse("missing flags read as not personal", KeyboardPresentationSpec.isPersonalCandidate(state, 5))
        assertTrue(KeyboardPresentationSpec.phraseAlternatives(state).single().personal)
    }

    @Test
    fun stripStarsTheReadingItShowsWhenSaved() {
        // The Phrase Wheel leaves out the selected reading, so its ★ shows in the strip.
        val saved = KhmerRenderState(
            segments = listOf(KhmerSegmentEntry(output = "ម៉ីលិ", input = "meyli")),
            phraseCandidates = listOf(
                KhmerPhraseCandidate(text = "ម៉ីលិ", personal = true),
                KhmerPhraseCandidate(text = "ម៉ែលី"),
            ),
            selectedPhraseIndex = 0,
        )
        assertTrue(KeyboardPresentationSpec.stripShowsPersonal(saved))
        assertFalse(KeyboardPresentationSpec.stripShowsPersonal(saved.copy(selectedPhraseIndex = 1)))

        val flat = KhmerRenderState(candidates = listOf("ម៉ីលិ"), candidatePersonal = listOf(true), selectedIndex = 0)
        assertTrue("a flat word reads its candidate flag", KeyboardPresentationSpec.stripShowsPersonal(flat))
        assertFalse(KeyboardPresentationSpec.stripShowsPersonal(KhmerRenderState()))
    }

    private fun segs(vararg inputs: String) =
        KhmerRenderState(segments = inputs.map { KhmerSegmentEntry(input = it) })

    @Test
    fun flatRomanCaret() =
        assertEquals(8, KeyboardPresentationSpec.romanRowCaretOffset(KhmerRenderState(), "knhomtouphsar", 8))

    @Test
    fun caretSkipsTheSeparator() =
        assertEquals(11, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "touphsar"), "knhomtouphsar", 8))

    @Test
    fun caretOnABoundarySitsAfterTheLetter() {
        assertEquals(5, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "touphsar"), "knhomtouphsar", 5))
        assertEquals(11, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "tov", "phsar"), "knhomtovphsar", 8))
    }

    @Test
    fun caretAtTheStart() =
        assertEquals(0, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "tov"), "knhomtov", 0))

    @Test
    fun noCaret() {
        assertNull(KeyboardPresentationSpec.romanRowCaretOffset(KhmerRenderState(), "abc", null))
        assertNull(
            KeyboardPresentationSpec.romanRowCaretOffset(
                segs("ab", "c").copy(segmentEditActive = true, segmentEditIndex = 0), "abc", 1,
            ),
        )
        assertNull(KeyboardPresentationSpec.romanRowCaretOffset(segs("ab"), "abcd", 3)) // stale, shorter state
    }

    // ── Forget a saved word (★) ──────────────────────────────────────────────

    @Test
    fun candidateRoman_isTheFocusedSegmentsRoman_elseTheComposition() {
        val segmented = KhmerRenderState(
            preedit = "ខ្ញុំទៅ",
            segments = listOf(KhmerSegmentEntry("ខ្ញុំ", "khnhom"), KhmerSegmentEntry("ទៅ", "tov", focused = true)),
            focusedSegmentIndex = 1,
        )
        assertEquals("tov", KeyboardPresentationSpec.candidateRoman(segmented))
        assertEquals("khnhom", KeyboardPresentationSpec.candidateRoman(KhmerRenderState(preedit = "khnhom")))
    }

    @Test
    fun phraseRoman_joinsThePhrasesSegmentRoman() {
        val state = KhmerRenderState(
            phraseCandidates = listOf(
                KhmerPhraseCandidate("ទៅ"),
                KhmerPhraseCandidate("ខ្ញុំ", segments = listOf(KhmerSegmentEntry("ខ្ញុំ", "khnhom")), personal = true),
            ),
        )
        assertEquals("khnhom", KeyboardPresentationSpec.phraseRoman(state, 1))
        assertEquals("", KeyboardPresentationSpec.phraseRoman(state, 5))
    }

    @Test
    fun rebuildInKhmerIdle_keepsTheNumberAndSymbolLayers() {
        assertEquals(KeyboardLayer.Numeric, KeyboardPresentationSpec.layerAfterRebuild(KeyboardLayer.Numeric, KeyboardState.Qwerty))
        assertEquals(KeyboardLayer.Symbols, KeyboardPresentationSpec.layerAfterRebuild(KeyboardLayer.Symbols, KeyboardState.Qwerty))
        assertEquals(KeyboardLayer.Qwerty, KeyboardPresentationSpec.layerAfterRebuild(KeyboardLayer.Qwerty, KeyboardState.Qwerty))
    }

    @Test
    fun rebuildInAnotherState_usesThatStatesLayer() {
        assertEquals(KeyboardLayer.Qwerty, KeyboardPresentationSpec.layerAfterRebuild(KeyboardLayer.Numeric, KeyboardState.English))
        assertEquals(KeyboardLayer.Qwerty, KeyboardPresentationSpec.layerAfterRebuild(KeyboardLayer.Symbols, KeyboardState.SuggestCharacter))
    }

    // ── A new field's handler behind the kept input view ──────────────────────

    @Test
    fun keysDrawnForAnotherStateRedrawForTheNewHandler() {
        val off = ShiftState.Off
        assertEquals(
            KeyRedraw.State,
            KeyboardPresentationSpec.redrawAfterFocus(ShownKeys(KeyboardState.English, off), KeyboardState.Qwerty, off),
        )
        assertEquals(
            KeyRedraw.State,
            KeyboardPresentationSpec.redrawAfterFocus(ShownKeys(KeyboardState.Qwerty, off), KeyboardState.English, off),
        )
        assertEquals(
            KeyRedraw.State,
            KeyboardPresentationSpec.redrawAfterFocus(ShownKeys(KeyboardState.SuggestCharacter, off), KeyboardState.Qwerty, off),
        )
    }

    @Test
    fun keysDrawnWithTheOldShiftAreRelabelled() {
        assertEquals(
            KeyRedraw.Relabel,
            KeyboardPresentationSpec.redrawAfterFocus(
                ShownKeys(KeyboardState.English, ShiftState.Locked), KeyboardState.English, ShiftState.Off,
            ),
        )
    }

    @Test
    fun keysThatAlreadyMatchStayAsTheyAre() {
        val off = ShiftState.Off
        assertEquals(
            KeyRedraw.None,
            KeyboardPresentationSpec.redrawAfterFocus(ShownKeys(KeyboardState.Qwerty, off), KeyboardState.Qwerty, off),
        )
        assertEquals(
            "before the input view exists there is nothing to redraw",
            KeyRedraw.None,
            KeyboardPresentationSpec.redrawAfterFocus(null, KeyboardState.English, off),
        )
    }
}
