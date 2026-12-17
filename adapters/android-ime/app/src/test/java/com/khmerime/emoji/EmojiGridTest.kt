package com.khmerime.emoji

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EmojiGridTest {

    private val sections = listOf(
        EmojiSection(EmojiSectionKind.Recent, listOf("a", "b", "c")),
        EmojiSection(EmojiSectionKind.Smileys, (1..10).map { "s$it" }),
        EmojiSection(EmojiSectionKind.Flags, listOf("f")),
    )

    @Test
    fun eachSection_startsOnANewRow() {
        val grid = EmojiGrid(sections, columns = 8)

        assertEquals(0, grid.startOf(EmojiSectionKind.Recent))
        assertEquals(8, grid.startOf(EmojiSectionKind.Smileys))
        assertEquals(24, grid.startOf(EmojiSectionKind.Flags))
        assertEquals(32, grid.cells.size)
        assertEquals("a", grid.cells[0])
        assertNull("padding after a short section", grid.cells[3])
        assertEquals("s10", grid.cells[17])
        assertEquals("f", grid.cells[24])
    }

    @Test
    fun sectionAt_namesTheSectionOfAPosition() {
        val grid = EmojiGrid(sections, columns = 8)

        assertEquals(EmojiSectionKind.Recent, grid.sectionAt(5))
        assertEquals(EmojiSectionKind.Smileys, grid.sectionAt(8))
        assertEquals(EmojiSectionKind.Smileys, grid.sectionAt(23))
        assertEquals(EmojiSectionKind.Flags, grid.sectionAt(31))
    }

    @Test
    fun startOf_aMissingSection_isNull() {
        val grid = EmojiGrid(sections.drop(1), columns = 8)

        assertNull(grid.startOf(EmojiSectionKind.Recent))
        assertEquals(EmojiSectionKind.Smileys, grid.sectionAt(0))
    }
}
