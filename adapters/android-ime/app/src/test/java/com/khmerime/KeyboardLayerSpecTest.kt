package com.khmerime

import com.khmerime.input.ShiftState
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.KeyboardLayer
import com.khmerime.layout.KeyboardLayerSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyboardLayerSpecTest {

    private fun allKeys(layer: KeyboardLayer) = KeyboardLayerSpec.rows(layer).flatten()

    @Test
    fun qwertyLayerMatchesKeyboardRows() {
        assertEquals(
            listOf(
                listOf("Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"),
                listOf("A", "S", "D", "F", "G", "H", "J", "K", "L"),
                listOf("✦", "Z", "X", "C", "V", "B", "N", "M", "⌫"),
                // no standalone "." on Qwerty (typeable from 123); 123 sits bottom-left,
                // En right of space. The globe lives in the idle tool pill.
                listOf("123", "Emoji", "space", "En", "↵"),
            ),
            KeyboardLayerSpec.rows(KeyboardLayer.Qwerty).map { row -> row.map { it.label } },
        )
    }

    // English mode: the ✦ slot (left of Z) becomes Shift. Letters show lowercase
    // until Shift is on, so the keycaps say what the next tap will type.
    @Test
    fun englishModeReplacesSparkleWithShift() {
        val row3 = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, ShiftState.Off)[2]
        assertEquals(KeyboardKeyAction.Shift, row3.first().action)
        assertEquals("⇧", row3.first().label)
        assertEquals(listOf("z", "x", "c", "v", "b", "n", "m"),
            row3.filter { it.action == KeyboardKeyAction.Insert }.map { it.label })
    }

    @Test
    fun shiftedEnglishShowsCapitals() {
        val once = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, ShiftState.Once)
        assertEquals("Q", once[0][0].label)
        assertEquals("⇧", once[2][0].label)
        val locked = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, ShiftState.Locked)
        assertEquals("Q", locked[0][0].label)
        assertEquals("⇪", locked[2][0].label)
    }

    // Drawn as icons like iOS: outline when off, filled for one letter, arrow over a bar when locked.
    @Test
    fun shiftKeyIconTracksShiftState() {
        fun icon(shift: ShiftState) = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, shift)[2][0].iconRes
        assertEquals(com.khmerime.R.drawable.ic_shift, icon(ShiftState.Off))
        assertEquals(com.khmerime.R.drawable.ic_shift_fill, icon(ShiftState.Once))
        assertEquals(com.khmerime.R.drawable.ic_capslock_fill, icon(ShiftState.Locked))
    }

    @Test
    fun englishLetterKeysStillSendLowercaseInput() {
        // The handler applies Shift; the key itself always carries the base letter.
        val keys = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, ShiftState.Locked).flatten()
        assertEquals("q", keys.first { it.label == "Q" }.input)
    }

    @Test
    fun khmerModeKeepsSparkleKey() {
        val row3 = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, shift = null)[2]
        assertEquals(KeyboardKeyAction.TogglePanel, row3.first().action)
    }

    @Test
    fun numericAndSymbolsLayersMatchModeSwitchRows() {
        assertEquals(
            listOf("#+=", ".", ",", "?", "!", "'", "⌫"),
            KeyboardLayerSpec.rows(KeyboardLayer.Numeric)[2].map { it.label },
        )
        assertEquals(
            listOf("ABC", "Emoji", "space", "En", "↵"),
            KeyboardLayerSpec.rows(KeyboardLayer.Numeric)[3].map { it.label },
        )
        assertEquals(
            listOf("123", ".", ",", "?", "!", "'", "⌫"),
            KeyboardLayerSpec.rows(KeyboardLayer.Symbols)[2].map { it.label },
        )
        assertEquals(
            listOf("ABC", "Emoji", "space", "En", "↵"),
            KeyboardLayerSpec.rows(KeyboardLayer.Symbols)[3].map { it.label },
        )
    }

    // ☺ sits next to the layer key on every layer, drawn as an icon.
    @Test
    fun everyLayerHasAnEmojiIconKeySecondInTheBottomRow() {
        KeyboardLayer.entries.forEach { layer ->
            val emoji = KeyboardLayerSpec.rows(layer).last()[1]
            assertEquals("$layer", KeyboardKeyAction.Emoji, emoji.action)
            assertTrue("$layer ☺ draws an icon", emoji.iconRes != null)
        }
    }

    // The next-keyboard globe lives in the idle tool pill (ADR-0022, revised 2026-12-17), so
    // the key rows carry none; the layer key (123 / ABC) sits bottom-left.
    @Test
    fun noLayerHasAGlobeKey_andTheLayerKeySitsBottomLeft() {
        KeyboardLayer.entries.forEach { layer ->
            val rows = KeyboardLayerSpec.rows(layer)
            assertTrue("$layer has no globe key", rows.flatten().none { it.action == KeyboardKeyAction.NextKeyboard })
            val bottomLeft = rows.last().first().action
            assertTrue(
                "$layer bottom-left switches layer, got $bottomLeft",
                bottomLeft == KeyboardKeyAction.SwitchToNumeric || bottomLeft == KeyboardKeyAction.SwitchToQwerty,
            )
        }
    }

    @Test
    fun visibleDigitsPunctuationAndSymbolsAreLiteralKeycaps() {
        val numericLiterals = allKeys(KeyboardLayer.Numeric).filter { it.action == KeyboardKeyAction.InsertLiteral }
        val symbolLiterals = allKeys(KeyboardLayer.Symbols).filter { it.action == KeyboardKeyAction.InsertLiteral }

        assertEquals("all 25 numeric-layer text keys must be literal", 25, numericLiterals.size)
        assertEquals("all 25 symbol-layer text keys must be literal", 25, symbolLiterals.size)
        assertEquals(
            KeyboardKeyAction.Insert,
            allKeys(KeyboardLayer.Qwerty).single { it.label == "O" }.action,
        )
    }

    @Test
    fun charPickKeyUsesSparkle() {
        val key = allKeys(KeyboardLayer.Qwerty).find { it.action == KeyboardKeyAction.TogglePanel }
        assertEquals("CharPick toggle must use ✦", "✦", key?.label)
    }

    @Test
    fun englishToggleKeyUsesEn() {
        KeyboardLayer.entries.forEach { layer ->
            val key = allKeys(layer).find { it.action == KeyboardKeyAction.ToggleEnglish }
            assertEquals("English toggle key in $layer must use En", "En", key?.label)
        }
    }

    @Test
    fun returnKeyUsesArrow() {
        KeyboardLayer.entries.forEach { layer ->
            val key = allKeys(layer).find { it.action == KeyboardKeyAction.Return }
            assertEquals("Return key in $layer must use ↵", "↵", key?.label)
        }
    }

    @Test
    fun backspaceKeyKeepsEraseSymbol() {
        KeyboardLayer.entries.forEach { layer ->
            val key = allKeys(layer).find { it.action == KeyboardKeyAction.Backspace }
            assertEquals("Backspace in $layer must stay ⌫", "⌫", key?.label)
        }
    }

    @Test
    fun khmerLayer_topRow_hasDigitHints() {
        val top = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty)[0]
        assertEquals(
            listOf("១", "២", "៣", "៤", "៥", "៦", "៧", "៨", "៩", "០"),
            top.map { it.hint },
        )
    }

    @Test
    fun englishLayer_hasNoHints() {
        listOf(ShiftState.Off, ShiftState.Once, ShiftState.Locked).forEach { shift ->
            val keys = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, shift).flatten()
            assertEquals("hints in English $shift", emptyList<String?>(), keys.mapNotNull { it.hint })
        }
    }

    @Test
    fun khmerMiddleAndBottomRows_carryMarkHints() {
        val rows = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty)
        assertEquals(listOf("។", "៕", "៖", "ៈ", "ៗ", "៘", "៚", "៛", "◌៊"), rows[1].map { it.hint })
        assertEquals(listOf(null, "◌័", "◌៌", "◌៍", "◌៏", "◌៎", "◌៑", "៙", null), rows[2].map { it.hint })
        assertEquals("៊", rows[1][8].hintInput)
    }

    @Test
    fun englishRows_haveNoMarkHints() {
        val rows = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, ShiftState.Off)
        assertTrue((rows[1] + rows[2]).all { it.hint == null })
    }

    @Test
    fun numericAndSymbolLayers_haveNoHints() {
        listOf(KeyboardLayer.Numeric, KeyboardLayer.Symbols).forEach { layer ->
            assertEquals("hints in $layer", emptyList<String?>(), allKeys(layer).mapNotNull { it.hint })
        }
    }
}
