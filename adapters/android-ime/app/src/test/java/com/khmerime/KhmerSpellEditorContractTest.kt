package com.khmerime

import com.khmerime.input.KhmerSpellEditor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KhmerSpellEditorContractTest {
    @Test
    fun meyliFix() {
        KhmerSpellEditor("ម៉ែលី").use { editor ->
            var snap = editor.selectSyllable(0)
            assertEquals(listOf("ម", "៉", "ែ"), snap.parts)
            editor.selectPart(2)
            editor.press("ី")
            editor.selectSyllable(1)
            editor.selectPart(1)
            snap = editor.press("ិ")
            assertEquals("ម៉ីលិ", snap.text)
            assertTrue(snap.canSave)
        }
    }

    @Test
    fun layoutFirstConsonantRowHasTenKeys() {
        val rows = KhmerSpellEditor.layout(0)
        assertEquals(4, rows.size)
        assertEquals(10, rows[0].size)
        assertEquals("text", rows[0][0].kind)
        assertEquals("backspace", rows[3].last().kind)
        assertEquals("coeng", rows[3][3].kind)
        assertEquals(null, rows[3][3].text)
    }

    @Test
    fun coengArmingSwitchesTabAndClusters() {
        KhmerSpellEditor("").use { editor ->
            editor.press("ស")
            var snap = editor.toggleCoeng()
            assertEquals(0, snap.tab)
            assertTrue(snap.coengArmed)
            editor.press("រ")
            snap = editor.press("ី")
            assertEquals("ស្រី", snap.text)
            assertEquals(1, snap.syllables.size)
        }
    }

    @Test
    fun tabCursorBackspaceAndSelectionRoundTrip() {
        KhmerSpellEditor("ស្រី").use { editor ->
            assertEquals(2, editor.setTab(2).tab)
            assertEquals(4, editor.setCursor(99).cursor)
            val snap = editor.selectSyllable(0)
            assertEquals(0, snap.selectedSyllable)
            assertEquals(null, editor.clearSelection().selectedSyllable)
            assertEquals("ស្រ", editor.backspace().text)
        }
    }
}
