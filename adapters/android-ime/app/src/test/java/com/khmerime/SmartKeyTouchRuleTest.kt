package com.khmerime

import com.khmerime.input.KeyboardState
import com.khmerime.input.KhmerRenderState
import com.khmerime.layout.KhmerInputChrome
import com.khmerime.layout.SmartKeyTarget
import com.khmerime.layout.SmartKeyTouchRule
import org.junit.Assert.assertEquals
import org.junit.Test

// While a word is typed (Khmer mode) the ✦ key rests: its top half types A and its bottom half
// types Z. Every other state keeps ✦ firing across its whole area.
class SmartKeyTouchRuleTest {

    private fun target(composing: Boolean, state: KeyboardState, y: Float) =
        SmartKeyTouchRule.target(composing, state, x = 40f, y = y, width = 160f, height = 120f)

    @Test
    fun whileComposing_topHalfOfSmartKey_typesA() {
        assertEquals(SmartKeyTarget.Letter("a"), target(true, KeyboardState.Qwerty, y = 0f))
        assertEquals(SmartKeyTarget.Letter("a"), target(true, KeyboardState.Qwerty, y = 59f))
    }

    @Test
    fun whileComposing_bottomHalfOfSmartKey_typesZ() {
        assertEquals(SmartKeyTarget.Letter("z"), target(true, KeyboardState.Qwerty, y = 60f))
        assertEquals(SmartKeyTarget.Letter("z"), target(true, KeyboardState.Qwerty, y = 119f))
    }

    @Test
    fun whileComposing_smartKeyNeverFires() {
        for (y in 0..119) {
            assertEquals(
                false,
                target(true, KeyboardState.Qwerty, y = y.toFloat()) == SmartKeyTarget.SmartKey,
            )
        }
        for (x in listOf(0f, 40f, 100f, 159f)) {
            val t = SmartKeyTouchRule.target(true, KeyboardState.Qwerty, x, 30f, 160f, 120f)
            assertEquals(false, t == SmartKeyTarget.SmartKey)
        }
    }

    @Test
    fun idle_smartKeyFiresAcrossItsWholeArea() {
        for (y in listOf(0f, 30f, 60f, 119f)) {
            assertEquals(SmartKeyTarget.SmartKey, target(false, KeyboardState.Qwerty, y))
        }
    }

    @Test
    fun charPick_smartKeyStaysActive() {
        for (composing in listOf(false, true)) {
            for (y in listOf(0f, 30f, 60f, 119f)) {
                assertEquals(SmartKeyTarget.SmartKey, target(composing, KeyboardState.SuggestCharacter, y))
            }
        }
    }

    @Test
    fun english_smartKeyKeepsItsArea() {
        assertEquals(SmartKeyTarget.SmartKey, target(true, KeyboardState.English, y = 100f))
    }

    // The dimmed look follows the chrome: on while a Composition is active, off once it ends
    // (commit, cancel, or backspace to empty all land on the idle presentation).
    @Test
    fun restingLook_followsTheComposition() {
        fun rests(state: KeyboardState, roman: String) =
            SmartKeyTouchRule.rests(KhmerInputChrome.presentation(state, roman, KhmerRenderState()))
        assertEquals(true, rests(KeyboardState.Qwerty, "kh"))
        assertEquals(false, rests(KeyboardState.Qwerty, ""))
        assertEquals(false, rests(KeyboardState.SuggestCharacter, ""))
        assertEquals(false, rests(KeyboardState.English, "kh"))
    }
}
