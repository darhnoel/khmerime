package com.khmerime.input

import com.google.gson.Gson

// KhmerImeSession
// ===============
// JNI wrapper around the Rust ImeSession. The Rust object is heap-allocated;
// its address is stored in `nativeHandle` and must be freed via `nativeDestroy`
// when no longer needed.
//
// Every method serialises the Rust `RenderState` to JSON and deserialises here
// so that the Kotlin side never manipulates Rust memory directly.

class KhmerImeSession {

    private val nativeHandle: Long = nativeCreate()

    fun focusIn(): KhmerRenderState = parse(nativeFocusIn(nativeHandle))
    fun focusOut(): KhmerRenderState = parse(nativeFocusOut(nativeHandle))
    fun processCharacter(ch: String): KhmerRenderState = parse(nativeProcessCharacter(nativeHandle, ch))
    // Deferred path: append the roman char without the candidate decode. The caller
    // preserves the last suggestions until recomputeNow() supplies current ones.
    fun processCharacterDeferred(ch: String): KhmerRenderState = parse(nativeProcessCharacterDeferred(nativeHandle, ch))
    // Run the deferred decode once typing pauses; fills the real candidates/segments.
    fun recomputeNow(): KhmerRenderState = parse(nativeRecomputeNow(nativeHandle))
    // Move the roman cursor by `delta` chars; the state's romanCursor is null at the end.
    fun moveRomanCursor(delta: Int): KhmerRenderState = parse(nativeMoveRomanCursor(nativeHandle, delta))
    fun processBackspace(): KhmerRenderState = parse(nativeProcessBackspace(nativeHandle))
    fun processSpace(): KhmerRenderState = parse(nativeProcessSpace(nativeHandle))
    fun processEnter(): KhmerRenderState = parse(nativeProcessEnter(nativeHandle))
    fun processLeft(): KhmerRenderState = parse(nativeProcessLeft(nativeHandle))
    fun processRight(): KhmerRenderState = parse(nativeProcessRight(nativeHandle))
    fun processTab(): KhmerRenderState = parse(nativeProcessTab(nativeHandle))
    fun focusSegment(index: Int): KhmerRenderState = parse(nativeFocusSegment(nativeHandle, index))
    fun processDigit(n: Int): KhmerRenderState = parse(nativeProcessDigit(nativeHandle, n))
    fun selectPhrase(index: Int): KhmerRenderState = parse(nativeSelectPhrase(nativeHandle, index))
    fun enterCharPick(): KhmerRenderState = parse(nativeEnterCharPick(nativeHandle))
    fun exitCharPick(): KhmerRenderState = parse(nativeExitCharPick(nativeHandle))

    // Standard/Smart toggle. Off = Standard (lexicon + fuzzy only). On = Smart, which attaches the
    // Model-mode visible refiner; the keystroke hot path stays Standard either way. Inert without a
    // registered provider.
    fun setModelMode(smart: Boolean) = nativeSetModelMode(nativeHandle, smart)
    fun isModelMode(): Boolean = nativeIsModelMode(nativeHandle)

    // Debounced model refine, OFF the keystroke hot path. `expectedRaw` is the roman captured when
    // the refine was scheduled; a stale one is dropped by the Rust staleness guard.
    fun refineWithModel(expectedRaw: String): KhmerRenderState =
        parse(nativeRefineWithModel(nativeHandle, expectedRaw))

    // Replace the personal words from the words file body (one `roman<TAB>khmer` per line, oldest
    // first). Saved words rank first and carry a star on every candidate path.
    fun setPersonalWords(tsv: String): KhmerRenderState = parse(nativeSetPersonalWords(nativeHandle, tsv))

    // The word the spelling screen opens on, or null when nothing is composing. Fetch it fresh
    // when the person taps the pencil and hold it only while spelling.
    fun spellTarget(): SpellTarget? = gson.fromJson(nativeSpellTarget(nativeHandle), SpellTarget::class.java)

    // Apply a spelled word after setPersonalWords added it. Returns the render state with the
    // commit text for a whole-composition target.
    fun finishSpell(target: SpellTarget, khmer: String): KhmerRenderState =
        parse(nativeFinishSpell(nativeHandle, target.segmentIndex ?: -1, target.roman, target.initial, khmer))

    // Replace Learned History and the learned pairs from the learned-words file body.
    fun setLearnedWords(tsv: String) = nativeSetLearnedWords(nativeHandle, tsv)
    // The learned-words file body to persist.
    fun learnedWordsTsv(): String = nativeLearnedWordsTsv(nativeHandle)
    // True once after learning, forgetting, restoring or clearing changed the learned words.
    fun takeLearnedChanged(): Boolean = nativeTakeLearnedChanged(nativeHandle)
    // Off for fields that must not teach the keyboard (see LearningPolicy).
    fun setLearningEnabled(enabled: Boolean) = nativeSetLearningEnabled(nativeHandle, enabled)

    // The next-word row for the stored context.
    fun nextWordRow(): NextWordRow = NextWordRow.parse(nativeNextWordRow(nativeHandle))
    // Resolves the context from the text before the caret, stores it, and returns its row.
    fun nextWordRowForText(textBeforeCaret: String): NextWordRow =
        NextWordRow.parse(nativeNextWordRowForText(nativeHandle, textBeforeCaret))
    // The person tapped `word` in the row: learns it and returns the row that follows it.
    fun acceptPrediction(word: String): NextWordRow = NextWordRow.parse(nativeAcceptPrediction(nativeHandle, word))
    // Removes the learned pair from the stored context to `word`; null when there is none.
    fun forgetLearned(word: String): ForgottenPair? = ForgottenPair.parse(nativeForgetLearned(nativeHandle, word))
    fun restoreLearned(pair: ForgottenPair) = nativeRestoreLearned(nativeHandle, pair.toJson())
    fun clearLearned() = nativeClearLearned(nativeHandle)

    private external fun nativeCreate(): Long
    private external fun nativeDestroy(handle: Long)
    private external fun nativeFocusIn(handle: Long): String
    private external fun nativeFocusOut(handle: Long): String
    private external fun nativeProcessCharacter(handle: Long, ch: String): String
    private external fun nativeProcessCharacterDeferred(handle: Long, ch: String): String
    private external fun nativeRecomputeNow(handle: Long): String
    private external fun nativeMoveRomanCursor(handle: Long, delta: Int): String
    private external fun nativeProcessBackspace(handle: Long): String
    private external fun nativeProcessSpace(handle: Long): String
    private external fun nativeProcessEnter(handle: Long): String
    private external fun nativeProcessLeft(handle: Long): String
    private external fun nativeProcessRight(handle: Long): String
    private external fun nativeProcessTab(handle: Long): String
    private external fun nativeFocusSegment(handle: Long, index: Int): String
    private external fun nativeProcessDigit(handle: Long, n: Int): String
    private external fun nativeSelectPhrase(handle: Long, index: Int): String
    private external fun nativeEnterCharPick(handle: Long): String
    private external fun nativeExitCharPick(handle: Long): String
    private external fun nativeSetModelMode(handle: Long, smart: Boolean)
    private external fun nativeIsModelMode(handle: Long): Boolean
    private external fun nativeRefineWithModel(handle: Long, expectedRaw: String): String
    private external fun nativeSetPersonalWords(handle: Long, tsv: String): String
    private external fun nativeSetLearnedWords(handle: Long, tsv: String)
    private external fun nativeLearnedWordsTsv(handle: Long): String
    private external fun nativeTakeLearnedChanged(handle: Long): Boolean
    private external fun nativeSetLearningEnabled(handle: Long, enabled: Boolean)
    private external fun nativeNextWordRow(handle: Long): String
    private external fun nativeNextWordRowForText(handle: Long, text: String): String
    private external fun nativeAcceptPrediction(handle: Long, word: String): String
    private external fun nativeForgetLearned(handle: Long, word: String): String
    private external fun nativeRestoreLearned(handle: Long, json: String)
    private external fun nativeClearLearned(handle: Long)
    private external fun nativeSpellTarget(handle: Long): String
    private external fun nativeFinishSpell(
        handle: Long,
        segmentIndex: Int,
        roman: String,
        initial: String,
        khmer: String,
    ): String

    companion object {
        init {
            System.loadLibrary("khmerime_android_ime")
        }

        private val gson = Gson()

        private fun parse(json: String): KhmerRenderState =
            gson.fromJson(json, KhmerRenderState::class.java)
    }
}
