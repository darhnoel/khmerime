package com.khmerime.layout

import com.khmerime.R
import com.khmerime.input.ShiftState

enum class KeyboardLayer {
    Qwerty,
    Numeric,
    Symbols,
}

enum class KeyboardKeyAction {
    Insert,
    InsertLiteral,
    NextKeyboard,
    TogglePanel,
    Shift,
    ToggleEnglish,
    Backspace,
    Space,
    Return,
    SwitchToQwerty,
    SwitchToNumeric,
    SwitchToSymbols,
}

data class KeyboardKey(
    val label: String,
    val action: KeyboardKeyAction,
    val input: String = label,
    // When set, the key renders this drawable instead of its text label (used
    // for the monochrome globe on the next-keyboard key). `label` is kept as the
    // accessibility / key-preview text.
    val iconRes: Int? = null,
    // Secondary glyph drawn small in the key's top-right corner. A long-press
    // inserts it in place of `input` (the Khmer top row carries digits).
    val hint: String? = null,
    // What a long-press inserts when it differs from the drawn `hint` (a combining
    // mark is drawn on a dotted circle but inserted bare). Null inserts `hint`.
    val hintInput: String? = null,
    // The key's accessibility action label for the hint long-press.
    val hintLabel: String? = null,
)

object KeyboardLayerSpec {
    // `shift` is non-null only in English mode: the ✦ slot becomes Shift and the
    // letter keycaps follow the Shift state (lowercase when off, capitals when on).
    // Khmer mode (null) keeps ✦ and the capital keycaps.
    fun rows(layer: KeyboardLayer, shift: ShiftState? = null): List<List<KeyboardKey>> = when (layer) {
        KeyboardLayer.Qwerty -> listOf(
            letters("qwertyuiop", shift, hints = if (shift == null) KHMER_DIGITS else null),
            letters("asdfghjkl", shift, marks = if (shift == null) QuickAccessSpec.keyMarks.subList(0, 9) else null),
            listOf(sparkleOrShift(shift)) +
                letters(
                    "zxcvbnm", shift,
                    marks = if (shift == null) QuickAccessSpec.keyMarks.subList(9, 16) else null,
                ) +
                special("⌫", KeyboardKeyAction.Backspace),
            listOf(
                // globe stays in the standard left position; En moves to the old
                // "." slot (right of space) so the left side isn't crowded.
                globeKey(),
                special("123", KeyboardKeyAction.SwitchToNumeric),
                special("space", KeyboardKeyAction.Space),
                special("En", KeyboardKeyAction.ToggleEnglish),
                special("↵", KeyboardKeyAction.Return),
            ),
        )

        KeyboardLayer.Numeric -> listOf(
            inserts(listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0")),
            inserts(listOf("-", "/", ":", ";", "(", ")", "¥", "&", "@", "\"")),
            listOf(special("#+=", KeyboardKeyAction.SwitchToSymbols)) +
                inserts(listOf(".", ",", "?", "!", "'")) +
                special("⌫", KeyboardKeyAction.Backspace),
            listOf(
                globeKey(),
                special("ABC", KeyboardKeyAction.SwitchToQwerty),
                special("space", KeyboardKeyAction.Space),
                special("En", KeyboardKeyAction.ToggleEnglish),
                special("↵", KeyboardKeyAction.Return),
            ),
        )

        KeyboardLayer.Symbols -> listOf(
            inserts(listOf("[", "]", "{", "}", "#", "%", "^", "*", "+", "=")),
            inserts(listOf("_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•")),
            listOf(special("123", KeyboardKeyAction.SwitchToNumeric)) +
                inserts(listOf(".", ",", "?", "!", "'")) +
                special("⌫", KeyboardKeyAction.Backspace),
            listOf(
                globeKey(),
                special("ABC", KeyboardKeyAction.SwitchToQwerty),
                special("space", KeyboardKeyAction.Space),
                special("En", KeyboardKeyAction.ToggleEnglish),
                special("↵", KeyboardKeyAction.Return),
            ),
        )
    }

    private val KHMER_DIGITS = listOf("១", "២", "៣", "៤", "៥", "៦", "៧", "៨", "៩", "០")

    private fun letters(
        keys: String,
        shift: ShiftState?,
        hints: List<String>? = null,
        marks: List<QuickAccessItem>? = null,
    ): List<KeyboardKey> =
        keys.mapIndexed { index, it ->
            val label = if (shift == ShiftState.Off) it.toString() else it.uppercase()
            val mark = marks?.get(index)
            KeyboardKey(
                label, KeyboardKeyAction.Insert, it.toString(),
                hint = hints?.get(index) ?: mark?.displayText,
                hintInput = mark?.commitText,
                hintLabel = mark?.accessibilityLabel,
            )
        }

    private fun sparkleOrShift(shift: ShiftState?): KeyboardKey = when (shift) {
        null -> special("✦", KeyboardKeyAction.TogglePanel)
        // Labels stay for accessibility / previews; the icon is what's drawn.
        ShiftState.Off -> KeyboardKey("⇧", KeyboardKeyAction.Shift, iconRes = R.drawable.ic_shift)
        ShiftState.Once -> KeyboardKey("⇧", KeyboardKeyAction.Shift, iconRes = R.drawable.ic_shift_fill)
        ShiftState.Locked -> KeyboardKey("⇪", KeyboardKeyAction.Shift, iconRes = R.drawable.ic_capslock_fill)
    }

    private fun inserts(keys: List<String>): List<KeyboardKey> =
        keys.map { KeyboardKey(it, KeyboardKeyAction.InsertLiteral) }

    private fun special(label: String, action: KeyboardKeyAction): KeyboardKey =
        KeyboardKey(label, action)

    // The next-keyboard key: a monochrome globe vector (ADR-0022). "Globe" is
    // the key-preview / accessibility label; the icon is what's drawn.
    private fun globeKey(): KeyboardKey =
        KeyboardKey("Globe", KeyboardKeyAction.NextKeyboard, iconRes = R.drawable.ic_tip_globe)
}
