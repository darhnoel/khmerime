package com.khmerime.emoji

import com.khmerime.layout.KeyViewStyle
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.KeyboardLayer
import com.khmerime.layout.KeyboardLayerSpec

// One place in the panel's bottom row: a keyboard key (ABC, ⌫) or a section button.
sealed interface EmojiPanelKey {
    data class Key(val key: KeyboardKey) : EmojiPanelKey
    data class Section(val kind: EmojiSectionKind) : EmojiPanelKey
}

// EmojiPanelSpec
// ==============
// The panel's bottom row: ABC (the 123 key's frame) · the eight section buttons · ⌫ (the return
// key's frame, with the normal ⌫ tap and hold-repeat).
object EmojiPanelSpec {
    fun bottomRow(): List<EmojiPanelKey> =
        listOf(EmojiPanelKey.Key(KeyboardKey("ABC", KeyboardKeyAction.SwitchToQwerty))) +
            EmojiSectionKind.values().map { EmojiPanelKey.Section(it) } +
            EmojiPanelKey.Key(KeyboardKey("⌫", KeyboardKeyAction.Backspace))

    // ABC and ⌫ keep their keyboard weights; the section buttons share what is left of the
    // keyboard's bottom row, so ABC and ⌫ come out exactly as wide as 123 and ↵.
    fun weightFor(place: EmojiPanelKey): Float = when (place) {
        is EmojiPanelKey.Key -> KeyViewStyle.weightFor(place.key)
        is EmojiPanelKey.Section -> sectionWeight
    }

    private val sectionWeight: Float by lazy {
        val row = bottomRow()
        val keyboard = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty).last().sumOf { KeyViewStyle.weightFor(it).toDouble() }
        val keys = row.filterIsInstance<EmojiPanelKey.Key>().sumOf { KeyViewStyle.weightFor(it.key).toDouble() }
        ((keyboard - keys) / row.count { it is EmojiPanelKey.Section }).toFloat()
    }
}
