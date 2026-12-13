package com.khmerime

import com.khmerime.input.KhmerSpellEditor
import com.khmerime.layout.SpellKeyRowSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Spelling keyboard key widths: each key takes `width` columns of a 10-column row (8 on the
// vowel tab).
class SpellKeyRowSpecTest {
    @Test
    fun consonantLastRowIsThreeFourThree() {
        val lastRow = KhmerSpellEditor.layout(0)[3]
        assertEquals(listOf(108, 108, 108, 432, 324), SpellKeyRowSpec.columnWidths(lastRow, 1080))
    }

    @Test
    fun vowelRowsAreEightAcross() {
        val firstRow = KhmerSpellEditor.layout(1)[0]
        assertEquals(List(8) { 135 }, SpellKeyRowSpec.columnWidths(firstRow, 1080))
    }

    @Test
    fun widthsAlwaysFillTheRow() {
        val row = KhmerSpellEditor.layout(2)[3]
        assertEquals(1001, SpellKeyRowSpec.columnWidths(row, 1001).sum())
    }

    @Test
    fun marksShowOnADottedCircle() {
        assertEquals("ក", SpellKeyRowSpec.keyLabel("ក", coengArmed = false))
        assertEquals("◌ា", SpellKeyRowSpec.keyLabel("ា", coengArmed = false))
        assertEquals("◌ុំ", SpellKeyRowSpec.keyLabel("ុំ", coengArmed = false))
        assertEquals("◌្រ", SpellKeyRowSpec.keyLabel("្រ", coengArmed = false))
        assertEquals("ឥ", SpellKeyRowSpec.keyLabel("ឥ", coengArmed = false))
        assertEquals("១", SpellKeyRowSpec.keyLabel("១", coengArmed = false))
    }

    @Test
    fun armedConsonantsShowTheirSubscriptAndLoIsInert() {
        assertEquals("◌្ក", SpellKeyRowSpec.keyLabel("ក", coengArmed = true))
        assertEquals("◌ា", SpellKeyRowSpec.keyLabel("ា", coengArmed = true))
        assertEquals("ឡ has no subscript form, so it stays plain", "ឡ", SpellKeyRowSpec.keyLabel("ឡ", coengArmed = true))
        assertTrue(SpellKeyRowSpec.isInert("ឡ", coengArmed = true))
        assertFalse(SpellKeyRowSpec.isInert("ឡ", coengArmed = false))
        assertFalse(SpellKeyRowSpec.isInert("រ", coengArmed = true))
    }

    @Test
    fun aSelectedPartOpensTheTabItsReplacementIsOn() {
        assertEquals(0, SpellKeyRowSpec.tabForPart("ម"))
        assertEquals(0, SpellKeyRowSpec.tabForPart("្រ"))
        assertEquals(1, SpellKeyRowSpec.tabForPart("ែ"))
        assertEquals(1, SpellKeyRowSpec.tabForPart("៉"))
        assertEquals(2, SpellKeyRowSpec.tabForPart("ឥ"))
        assertEquals(2, SpellKeyRowSpec.tabForPart("៎"))
        assertEquals(null, SpellKeyRowSpec.tabForPart("x"))
    }
}
