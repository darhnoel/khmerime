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
    fun digitsKind_showsDigits() {
        val row = NextWordRow(NextWordKind.Digits, emptyList())
        assertEquals(RowContent.Digits, SuggestionRowSpec.content(row, nextWordEnabled = true))
    }

    @Test
    fun nullRow_showsDigits() {
        assertEquals(RowContent.Digits, SuggestionRowSpec.content(null, nextWordEnabled = true))
    }

    @Test
    fun emptyStartOrNextRow_showsDigits() {
        assertEquals(RowContent.Digits, SuggestionRowSpec.content(NextWordRow(NextWordKind.Start, emptyList()), nextWordEnabled = true))
        assertEquals(RowContent.Digits, SuggestionRowSpec.content(NextWordRow(NextWordKind.Next, emptyList()), nextWordEnabled = true))
    }

    @Test
    fun disabled_showsDigits() {
        val row = NextWordRow(NextWordKind.Start, words)
        assertEquals(RowContent.Digits, SuggestionRowSpec.content(row, nextWordEnabled = false))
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
