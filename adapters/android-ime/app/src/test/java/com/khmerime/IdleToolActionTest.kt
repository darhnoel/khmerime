package com.khmerime

import com.khmerime.input.KeyboardAppearance
import com.khmerime.layout.IdleTool
import com.khmerime.layout.IdleToolAction
import com.khmerime.layout.idleToolAction
import org.junit.Assert.assertEquals
import org.junit.Test

class IdleToolActionTest {
    @Test fun appearanceTool_setsTheNextAppearance() =
        assertEquals(IdleToolAction.SetAppearance(KeyboardAppearance.Dark), idleToolAction(IdleTool.Appearance, KeyboardAppearance.Light))

    @Test fun appearanceTool_cyclesSystemLightDarkSystem() {
        assertEquals(IdleToolAction.SetAppearance(KeyboardAppearance.Light), idleToolAction(IdleTool.Appearance, KeyboardAppearance.System))
        assertEquals(IdleToolAction.SetAppearance(KeyboardAppearance.System), idleToolAction(IdleTool.Appearance, KeyboardAppearance.Dark))
    }

    @Test fun settingsTool_opensSettings() =
        assertEquals(IdleToolAction.OpenSettings, idleToolAction(IdleTool.Settings, KeyboardAppearance.System))

    @Test fun globeTool_switchesToTheNextKeyboard() =
        assertEquals(IdleToolAction.NextKeyboard, idleToolAction(IdleTool.Globe, KeyboardAppearance.System))

    @Test fun voiceTool_startsListening() =
        assertEquals(IdleToolAction.StartVoice, idleToolAction(IdleTool.Voice, KeyboardAppearance.System))

    @Test fun savedWordsTool_opensSavedWords() =
        assertEquals(IdleToolAction.OpenSavedWords, idleToolAction(IdleTool.SavedWords, KeyboardAppearance.System))
}
