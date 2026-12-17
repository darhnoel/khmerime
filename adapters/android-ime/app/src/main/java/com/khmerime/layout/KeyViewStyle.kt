package com.khmerime.layout

object KeyViewStyle {
    fun weightFor(key: KeyboardKey): Float = when (key.action) {
        KeyboardKeyAction.Space -> 4f
        // Return matches the other bottom-row side keys, so the space bar sits in the middle.
        KeyboardKeyAction.Return,
        KeyboardKeyAction.Emoji,
        KeyboardKeyAction.TogglePanel,
        KeyboardKeyAction.Shift,
        KeyboardKeyAction.ToggleEnglish,
        KeyboardKeyAction.Backspace,
        KeyboardKeyAction.NextKeyboard,
        KeyboardKeyAction.SwitchToQwerty,
        KeyboardKeyAction.SwitchToNumeric,
        KeyboardKeyAction.SwitchToSymbols -> 1.3f
        KeyboardKeyAction.Insert,
        KeyboardKeyAction.InsertLiteral -> 1f
    }

    fun isAction(key: KeyboardKey): Boolean =
        key.action != KeyboardKeyAction.Insert && key.action != KeyboardKeyAction.InsertLiteral
}
