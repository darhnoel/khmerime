package com.khmerime.emoji

import org.junit.Assert.assertEquals
import org.junit.Test

class EmojiRecentsTest {

    @Test
    fun adding_putsTheEmojiFirst() {
        assertEquals(listOf("🔥", "😀", "🐻"), EmojiRecents.adding("🔥", listOf("😀", "🐻")))
    }

    @Test
    fun adding_anEmojiAlreadyThere_movesItToTheFront() {
        assertEquals(listOf("🐻", "😀", "🔥"), EmojiRecents.adding("🐻", listOf("😀", "🔥", "🐻")))
    }

    @Test
    fun adding_keepsAtMostThreeGridRows() {
        val full = (0 until 24).map { "e$it" }

        val after = EmojiRecents.adding("🔥", full)

        assertEquals(24, after.size)
        assertEquals("🔥", after.first())
        assertEquals("e22", after.last())
    }

    @Test
    fun serialize_roundTrips_andIgnoresBlankLines() {
        val list = listOf("👍🏽", "❤️", "🇰🇭", "👨‍👩‍👧")

        assertEquals(list, EmojiRecents.parse(EmojiRecents.serialize(list)))
        assertEquals(emptyList<String>(), EmojiRecents.parse(""))
        assertEquals(listOf("😀"), EmojiRecents.parse("\n😀\n\n"))
    }
}
