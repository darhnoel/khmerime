package com.khmerime

import com.khmerime.dashboard.SavedWordsFilter
import com.khmerime.dashboard.ScrollThumbMath
import com.khmerime.input.PersonalWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// The saved-words list: newest first, search over roman (any case) and Khmer (substring).
class SavedWordsFilterTest {

    // File order: oldest first.
    private val words = listOf(
        PersonalWord("sokna", "សុខណា"),
        PersonalWord("sreyneang", "ស្រីនាង"),
        PersonalWord("sorali", "សុរាលិ"),
        PersonalWord("meyli", "ម៉ីលិ"),
    )

    @Test
    fun newestFirst() {
        assertEquals(
            listOf("meyli", "sorali", "sreyneang", "sokna"),
            SavedWordsFilter.visible(words, "").map { it.word.roman },
        )
    }

    @Test
    fun matchesRomanIgnoringCase() {
        val matches = SavedWordsFilter.visible(words, "MEY")

        assertEquals(listOf(PersonalWord("meyli", "ម៉ីលិ")), matches.map { it.word })
        assertEquals(0..2, matches.single().romanRange)
        assertNull(matches.single().khmerRange)
    }

    @Test
    fun matchesKhmerSubstring() {
        val matches = SavedWordsFilter.visible(words, "លិ")

        assertEquals(listOf("meyli", "sorali"), matches.map { it.word.roman })
        assertEquals(3..4, matches.first().khmerRange)
        assertNull(matches.first().romanRange)
    }

    @Test
    fun emptyQueryReturnsAll() {
        val matches = SavedWordsFilter.visible(words, "")

        assertEquals(4, matches.size)
        assertTrue(matches.all { it.romanRange == null && it.khmerRange == null })
        assertEquals(4, SavedWordsFilter.visible(words, "  ").size)
    }

    @Test
    fun romanMatchAnywhereInTheWord() {
        val matches = SavedWordsFilter.visible(words, "so")

        assertEquals(listOf("sorali", "sokna"), matches.map { it.word.roman })
        assertEquals(0..1, matches.first().romanRange)
    }

    @Test
    fun searchShowsFromThirtyWords() {
        assertEquals(30, SavedWordsFilter.SEARCH_THRESHOLD)
        assertFalse(SavedWordsFilter.showsSearch(29))
        assertTrue(SavedWordsFilter.showsSearch(30))
    }

    @Test
    fun countIsTotalOrShownOfTotal() {
        assertEquals("512", SavedWordsFilter.countLabel(shown = 512, total = 512, query = ""))
        assertEquals("4 / 512", SavedWordsFilter.countLabel(shown = 4, total = 512, query = "so"))
        assertEquals("0 / 512", SavedWordsFilter.countLabel(shown = 0, total = 512, query = "zz"))
    }

    @Test
    fun doneNeedsRomanAndKhmer() {
        assertTrue(SavedWordsFilter.canSave("meyli", "ម៉ីលិ"))
        assertFalse(SavedWordsFilter.canSave("", "ម៉ីលិ"))
        assertFalse(SavedWordsFilter.canSave("meyli", ""))
        assertFalse(SavedWordsFilter.canSave("  ", "ម៉ីលិ"))
    }

    // A saved word never holds a space: every kind of space goes, the rest stays as typed.
    @Test
    fun cleanKeepsWhatWasTypedButNoSpaceOfAnyKind() {
        assertEquals("MeyLi", SavedWordsFilter.clean("MeyLi"))
        assertEquals("meyli", SavedWordsFilter.clean(" mey\tli\n"))
        assertEquals("meyli", SavedWordsFilter.clean("mey li\r\n"))
        // No-break space, zero-width space, ideographic space, line separator.
        assertEquals("ម៉ីលិ", SavedWordsFilter.clean("ម៉ី\u00A0លិ"))
        assertEquals("ម៉ីលិ", SavedWordsFilter.clean("ម៉ី\u200Bលិ"))
        assertEquals("ម៉ីលិ", SavedWordsFilter.clean("ម៉ី\u3000លិ\u2028"))
        assertEquals("ម៉ីលិ", SavedWordsFilter.clean("ម៉ី លិ"))
        // Zero-width joiner and non-joiner shape Khmer; they stay.
        assertEquals("ក\u200Cខ\u200D", SavedWordsFilter.clean("ក\u200Cខ\u200D"))
    }

    // The roman becomes a lookup key of its ASCII letters and digits (Rust normalize_pack_key);
    // a roman with none of them could never match, so Done stays off.
    @Test
    fun doneNeedsALatinLetterOrDigitInTheRoman() {
        assertFalse(SavedWordsFilter.canSave("មីលី", "ម៉ីលិ"))
        assertFalse(SavedWordsFilter.canSave("-·-", "ម៉ីលិ"))
        assertFalse(SavedWordsFilter.canSave("é", "ម៉ីលិ"))
        assertTrue(SavedWordsFilter.canSave("mey-li", "ម៉ីលិ"))
        assertTrue(SavedWordsFilter.canSave("2", "២"))
    }

    @Test
    fun doneRefusesAFieldOfOnlySpaces() {
        assertFalse(SavedWordsFilter.canSave("meyli", "\u200B \u00A0"))
    }

    // The delete confirm box names the word: the Khmer, a middle dot, the roman.
    @Test
    fun deleteMessageShowsKhmerThenRoman() {
        assertEquals("\u1798\u17B8\u179B\u17B8 \u00B7 meyli", SavedWordsFilter.deleteMessage(PersonalWord("meyli", "\u1798\u17B8\u179B\u17B8")))
        assertEquals("\u179F\u17D2\u179A\u17B8\u1793\u17B6\u1784 \u00B7 SreyNeang", SavedWordsFilter.deleteMessage(PersonalWord("SreyNeang", "\u179F\u17D2\u179A\u17B8\u1793\u17B6\u1784")))
    }

    @Test
    fun thumbFollowsTheScroll() {
        // 1000 px of content, 250 visible, 200 px track: thumb 50 px.
        assertEquals(50f, ScrollThumbMath.height(track = 200f, extent = 250, range = 1000, min = 20f), 0.01f)
        assertEquals(20f, ScrollThumbMath.height(track = 200f, extent = 10, range = 1000, min = 20f), 0.01f)
        assertEquals(0f, ScrollThumbMath.top(track = 200f, thumb = 50f, offset = 0, extent = 250, range = 1000), 0.01f)
        assertEquals(150f, ScrollThumbMath.top(track = 200f, thumb = 50f, offset = 750, extent = 250, range = 1000), 0.01f)
    }

    @Test
    fun draggingTheThumbPicksARow() {
        assertEquals(0, ScrollThumbMath.positionAt(fraction = 0f, count = 40))
        assertEquals(39, ScrollThumbMath.positionAt(fraction = 1f, count = 40))
        assertEquals(20, ScrollThumbMath.positionAt(fraction = 0.5f, count = 41))
        assertEquals(0, ScrollThumbMath.positionAt(fraction = -3f, count = 40))
    }
}
