package com.khmerime.layout

import com.khmerime.input.KhmerRenderState
import com.khmerime.input.KeyboardState
import com.khmerime.input.ShiftState

// One selectable card in the Phrase Wheel: the phrase text plus its index into the
// render state's phraseCandidates (so a tap maps to selectPhrase).
data class PhraseAlternative(
    val index: Int,
    val text: String,
    val fromModel: Boolean = false,
    val lexiconVerified: Boolean = true,
    // A saved personal word (★).
    val personal: Boolean = false,
)

// What the drawn keys show: the state that lights En or ✦, and the Shift their keycaps have.
data class ShownKeys(val state: KeyboardState, val shift: ShiftState)

// How the drawn keys catch up with a handler: nothing, new keycaps in place, or the whole state.
enum class KeyRedraw { None, Relabel, State }

object KeyboardPresentationSpec {
    fun suggestionCandidates(state: KhmerRenderState): List<String> = state.candidates

    // True when word candidate `index` is a saved personal word (★). Tolerates a render state
    // without the parallel flags.
    fun isPersonalCandidate(state: KhmerRenderState, index: Int): Boolean =
        state.candidatePersonal.getOrNull(index) == true

    // The roman a word candidate was matched on: the focused segment's roman, else the whole
    // composition. Forget on a ★ chip removes the saved word for this roman.
    fun candidateRoman(state: KhmerRenderState): String =
        state.segments.getOrNull(state.focusedSegmentIndex ?: -1)?.input ?: state.preedit

    // The roman of phrase candidate `index` (its segments' roman joined); empty when there is none.
    fun phraseRoman(state: KhmerRenderState, index: Int): String =
        state.phraseCandidates.getOrNull(index)?.segments.orEmpty().joinToString(separator = "") { it.input }

    // The Phrase Wheel cards (ADR-0015): whole-phrase alternatives EXCLUDING the one the
    // strip previews (selectedPhraseIndex). Empty → the strip stands alone.
    fun phraseAlternatives(state: KhmerRenderState): List<PhraseAlternative> =
        state.phraseCandidates.mapIndexedNotNull { index, candidate ->
            if (index == state.selectedPhraseIndex) null
            else PhraseAlternative(
                index,
                candidate.text,
                candidate.fromModel,
                candidate.lexiconVerified,
                candidate.personal,
            )
        }

    // Composition shows the Phrase Wheel in the chip row; CharPick and Segment Edit show
    // word candidates instead.
    fun showsPhraseWheel(keyboardState: KeyboardState?, state: KhmerRenderState): Boolean =
        keyboardState != KeyboardState.SuggestCharacter &&
            !state.segmentEditActive &&
            phraseAlternatives(state).isNotEmpty()

    fun preeditText(keyboardState: KeyboardState?, state: KhmerRenderState): String =
        if (keyboardState == KeyboardState.SuggestCharacter ||
            keyboardState == KeyboardState.English) "" else state.preedit

    fun renderStateReplacesKeyboardLayer(keyboardState: KeyboardState?): Boolean =
        false

    fun isToggleActive(key: KeyboardKey, keyboardState: KeyboardState): Boolean =
        key.action == KeyboardKeyAction.TogglePanel && keyboardState == KeyboardState.SuggestCharacter

    fun romanRowText(state: KhmerRenderState, romanBuffer: String): String {
        if (state.segments.isEmpty()) return romanBuffer
        val editIndex = if (state.segmentEditActive) state.segmentEditIndex else null
        val parts = state.segments.mapIndexed { i, seg ->
            if (i == editIndex) "[${seg.input}]" else seg.input
        }
        val joined = parts.joinToString(ROMAN_ROW_SEPARATOR)
        return if (state.segmentEditActive) "✏ $joined" else joined
    }

    // Where the roman cursor's caret goes in romanRowText: a char offset into that text. The
    // cursor counts roman letters only, so each " · " before it adds to the offset; a cursor on a
    // segment boundary sits after the letter it follows. Null when there is no cursor, in Segment
    // Edit Mode, or when the cursor is past the roman the row shows.
    fun romanRowCaretOffset(state: KhmerRenderState, romanBuffer: String, cursor: Int?): Int? {
        if (cursor == null || cursor < 0 || state.segmentEditActive) return null
        if (state.segments.isEmpty()) return if (cursor <= romanBuffer.length) cursor else null
        var start = 0
        state.segments.forEachIndexed { i, seg ->
            val end = start + seg.input.length
            if (cursor <= end) return cursor + i * ROMAN_ROW_SEPARATOR.length
            start = end
        }
        return null
    }

    // True when the reading the strip shows is a saved personal word, so the strip draws its ★
    // (the Phrase Wheel leaves the selected reading out). Segment Edit Mode marks its word
    // candidates instead.
    fun stripShowsPersonal(state: KhmerRenderState): Boolean = when {
        state.segmentEditActive -> false
        state.segments.isNotEmpty() -> state.phraseCandidates.getOrNull(state.selectedPhraseIndex)?.personal == true
        else -> isPersonalCandidate(state, state.selectedIndex ?: 0) && state.candidates.isNotEmpty()
    }

    fun segmentKhmerTexts(state: KhmerRenderState): List<String> =
        state.segments.map { it.output }

    fun focusedSegmentIndex(state: KhmerRenderState): Int? =
        if (state.segments.isEmpty()) null else state.focusedSegmentIndex

    fun isKeyActive(
        key: KeyboardKey,
        keyboardState: KeyboardState,
        shift: ShiftState = ShiftState.Off,
    ): Boolean = when (key.action) {
        KeyboardKeyAction.TogglePanel -> keyboardState == KeyboardState.SuggestCharacter
        KeyboardKeyAction.ToggleEnglish -> keyboardState == KeyboardState.English
        KeyboardKeyAction.Shift -> shift != ShiftState.Off
        else -> false
    }

    // While a word is typed (a Composition is active) En and 123 rest: dimmed, and a tap does
    // nothing. 123 sits next to Z and C, so a slip there would otherwise switch the layer mid-word.
    // The ✦ key rests too, through its own touch routing (SmartKeyTouchRule).
    fun isKeyResting(key: KeyboardKey, composing: Boolean): Boolean =
        composing && key.action in RESTS_WHILE_COMPOSING

    private val RESTS_WHILE_COMPOSING =
        setOf(KeyboardKeyAction.ToggleEnglish, KeyboardKeyAction.SwitchToNumeric, KeyboardKeyAction.Emoji)

    // The Shift state the key layout should draw: only English mode has a Shift key.
    fun layoutShift(keyboardState: KeyboardState?, shift: ShiftState): ShiftState? =
        if (keyboardState == KeyboardState.English) shift else null

    // Suggest Character is tap-based: suppress the session's default selection so
    // no chip is highlighted (parity with iOS CharPick). Other modes pass through.
    fun selectedCandidateIndex(keyboardState: KeyboardState?, state: KhmerRenderState): Int? =
        if (keyboardState == KeyboardState.SuggestCharacter) null else state.selectedIndex

    fun keyboardLayerForState(keyboardState: KeyboardState?): KeyboardLayer = when (keyboardState) {
        KeyboardState.SuggestCharacter,
        KeyboardState.Qwerty,
        KeyboardState.English,
        null -> KeyboardLayer.Qwerty
        KeyboardState.Panel -> KeyboardLayer.Qwerty
    }

    // What the kept input view needs when a new field's handler takes over: its keys were drawn for
    // the previous handler.
    fun redrawAfterFocus(shown: ShownKeys?, state: KeyboardState, shift: ShiftState): KeyRedraw = when {
        shown == null -> KeyRedraw.None
        shown.state != state -> KeyRedraw.State
        shown.shift != shift -> KeyRedraw.Relabel
        else -> KeyRedraw.None
    }

    // The layer a rebuilt input view shows. The Khmer idle state keeps the layer the person was
    // typing on (123 or #+=); other states take their own layer.
    fun layerAfterRebuild(previous: KeyboardLayer, keyboardState: KeyboardState?): KeyboardLayer =
        if (keyboardState == KeyboardState.Qwerty) previous else keyboardLayerForState(keyboardState)

    // Display-only: a candidate beginning with the Khmer coeng sign (U+17D2) is
    // an invisible subscript joiner, so prefix a dotted circle (U+25CC) to make
    // the Coeng Form legible on the chip. Insertion still uses the raw candidate
    // (selection is by index). Mirrors iOS CandidateDisplayText.
    fun candidateDisplayLabel(candidate: String): String =
        if (candidate.firstOrNull() == COENG_SIGN) "$DOTTED_CIRCLE$candidate" else candidate

    private const val ROMAN_ROW_SEPARATOR = " · "
    private const val COENG_SIGN = '្'
    private const val DOTTED_CIRCLE = "◌"

}
