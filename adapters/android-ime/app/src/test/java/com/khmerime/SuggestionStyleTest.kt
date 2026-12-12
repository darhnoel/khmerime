package com.khmerime

import com.khmerime.views.SuggestionStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

// Suggestions are plain text on the keyboard glass, as on iOS
// (CandidateRowView.rebuild, PhraseWheelView.rebuild).
class SuggestionStyleTest {
    @Test
    fun selectedWordIsEmphasisedOthersMuted() {
        assertEquals(SuggestionStyle.Selected, SuggestionStyle.forCandidate(index = 1, selectedIndex = 1))
        assertEquals(SuggestionStyle.Muted, SuggestionStyle.forCandidate(index = 0, selectedIndex = 1))
    }

    @Test
    fun withNothingSelectedEveryWordIsPlain() {
        // iOS charPick: every candidate in the primary label color.
        assertEquals(SuggestionStyle.Plain, SuggestionStyle.forCandidate(index = 0, selectedIndex = null))
    }

    @Test
    fun sizesMatchIos() {
        assertEquals(18f, SuggestionStyle.Selected.textSizeSp, 0f)
        assertEquals(18f, SuggestionStyle.Muted.textSizeSp, 0f)
        assertEquals(18f, SuggestionStyle.Plain.textSizeSp, 0f)
        assertEquals(20f, SuggestionStyle.Phrase.textSizeSp, 0f)
    }

    @Test
    fun onlySelectedIsBold() {
        assertTrue(SuggestionStyle.Selected.bold)
        SuggestionStyle.entries.filter { it != SuggestionStyle.Selected }.forEach { assertTrue(!it.bold) }
    }

    @Test
    fun mutedUsesIosSecondaryLabel() {
        // iOS .secondaryLabel: (60,60,67) at 60% light, (235,235,245) at 60% dark.
        assertEquals(0x993C3C43.toInt(), SuggestionStyle.Muted.textColor(isDark = false))
        assertEquals(0x99EBEBF5.toInt(), SuggestionStyle.Muted.textColor(isDark = true))
        assertEquals(0xFF000000.toInt(), SuggestionStyle.Selected.textColor(isDark = false))
        assertEquals(0xFFFFFFFF.toInt(), SuggestionStyle.Plain.textColor(isDark = true))
        assertNotEquals(SuggestionStyle.Muted.textColor(false), SuggestionStyle.Plain.textColor(false))
    }
}
