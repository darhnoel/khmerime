package com.khmerime.layout

import com.khmerime.input.KeyboardAppearance
import com.khmerime.input.next

// IdleToolAction
// ==============
// What a tap on a row 1 tool does. The globe switches to the next keyboard; the look cycles in
// place; settings and saved words open the KhmerIME app, because the keyboard never hosts settings.

sealed interface IdleToolAction {
    data object NextKeyboard : IdleToolAction
    data class SetAppearance(val appearance: KeyboardAppearance) : IdleToolAction
    data object OpenSettings : IdleToolAction
    data object OpenSavedWords : IdleToolAction
    data object StartVoice : IdleToolAction
}

fun idleToolAction(tool: IdleTool, current: KeyboardAppearance): IdleToolAction = when (tool) {
    IdleTool.Globe -> IdleToolAction.NextKeyboard
    IdleTool.Appearance -> IdleToolAction.SetAppearance(current.next())
    IdleTool.Settings -> IdleToolAction.OpenSettings
    IdleTool.SavedWords -> IdleToolAction.OpenSavedWords
    IdleTool.Voice -> IdleToolAction.StartVoice
}
