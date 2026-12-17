package com.khmerime.emoji

import com.khmerime.layout.KeyViewStyle
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.KeyboardLayer
import com.khmerime.layout.KeyboardLayerSpec
import org.junit.Assert.assertEquals
import org.junit.Test

class EmojiPanelSpecTest {

    private val row = EmojiPanelSpec.bottomRow()

    @Test
    fun bottomRow_isAbc_nineSections_backspace() {
        assertEquals(11, row.size)
        val abc = row.first() as EmojiPanelKey.Key
        assertEquals("ABC", abc.key.label)
        assertEquals(KeyboardKeyAction.SwitchToQwerty, abc.key.action)
        val backspace = row.last() as EmojiPanelKey.Key
        assertEquals(KeyboardKeyAction.Backspace, backspace.key.action)
        assertEquals(
            listOf("🕘", "😀", "🐻", "🍔", "⚽", "🚗", "💡", "❤️", "🏳️"),
            row.drop(1).dropLast(1).map { (it as EmojiPanelKey.Section).kind.icon },
        )
    }

    @Test
    fun sections_followTheGridOrder_withEnglishLabels() {
        assertEquals(
            listOf(
                "Recent", "Smileys & People", "Animals", "Food", "Activities", "Travel",
                "Objects", "Symbols", "Flags",
            ),
            row.filterIsInstance<EmojiPanelKey.Section>().map { it.kind.label },
        )
    }

    @Test
    fun abc_hasThe123Frame_andBackspaceTheReturnFrame() {
        val bottom = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty).last()
        val numeric = bottom.first { it.action == KeyboardKeyAction.SwitchToNumeric }
        val enter = bottom.first { it.action == KeyboardKeyAction.Return }

        assertEquals(KeyViewStyle.weightFor(numeric), KeyViewStyle.weightFor((row.first() as EmojiPanelKey.Key).key))
        assertEquals(KeyViewStyle.weightFor(enter), KeyViewStyle.weightFor((row.last() as EmojiPanelKey.Key).key))
    }

    @Test
    fun bottomRow_spansTheWidthOfTheKeyboardsBottomRow() {
        val keyboard = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty).last().sumOf { KeyViewStyle.weightFor(it).toDouble() }
        val panel = row.sumOf { EmojiPanelSpec.weightFor(it).toDouble() }

        assertEquals(keyboard, panel, 1e-4)
    }
}
