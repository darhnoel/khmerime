package com.khmerime

import com.khmerime.input.NextWordItem
import com.khmerime.input.NextWordKind
import com.khmerime.input.NextWordRow
import com.khmerime.layout.RowContent
import com.khmerime.layout.SuggestionRowSpec
import org.junit.Assert.assertEquals
import org.junit.Test

class SuggestionRowSpecTest {
    private val words = listOf("ខ្ញុំ", "សួស្តី", "អរគុណ", "ទៅ", "មក", "បាន", "មាន", "ជា").map { NextWordItem(it) }

    @Test
    fun content_withNoPrediction_isTheStarterRow() {
        val row = NextWordRow(NextWordKind.Start, words)
        assertEquals(RowContent.Words(words), SuggestionRowSpec.content(row, nextWordEnabled = true))
    }

    @Test
    fun content_whenDisabled_isEmpty() {
        val row = NextWordRow(NextWordKind.Start, words)
        assertEquals(RowContent.Empty, SuggestionRowSpec.content(row, nextWordEnabled = false))
    }

    @Test
    fun content_whenNotLoaded_isEmpty() {
        assertEquals(RowContent.Empty, SuggestionRowSpec.content(null, nextWordEnabled = true))
    }

    @Test
    fun emptyStartOrNextRow_isEmpty() {
        assertEquals(RowContent.Empty, SuggestionRowSpec.content(NextWordRow(NextWordKind.Start, emptyList()), nextWordEnabled = true))
        assertEquals(RowContent.Empty, SuggestionRowSpec.content(NextWordRow(NextWordKind.Next, emptyList()), nextWordEnabled = true))
    }

    @Test
    fun startRow_showsAllEightWords() {
        val row = NextWordRow(NextWordKind.Start, words)
        assertEquals(RowContent.Words(words), SuggestionRowSpec.content(row, nextWordEnabled = true))
    }

    @Test
    fun maxItems_capsTheWords() {
        val row = NextWordRow(NextWordKind.Start, words)
        assertEquals(RowContent.Words(words.take(3)), SuggestionRowSpec.content(row, nextWordEnabled = true, maxItems = 3))
    }

    @Test
    fun nextRow_keepsLearnedFlags() {
        val items = listOf(NextWordItem("ខ្ញុំ", learned = true), NextWordItem("ទៅ"))
        val row = NextWordRow(NextWordKind.Next, items)
        assertEquals(RowContent.Words(items), SuggestionRowSpec.content(row, nextWordEnabled = true))
    }
}
