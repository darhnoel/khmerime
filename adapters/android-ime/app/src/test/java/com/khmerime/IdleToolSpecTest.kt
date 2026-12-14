package com.khmerime

import com.khmerime.input.KeyboardAppearance
import com.khmerime.layout.IdleTool
import com.khmerime.layout.IdleToolIcon
import com.khmerime.layout.IdleToolSpec
import org.junit.Assert.assertEquals
import org.junit.Test

class IdleToolSpecTest {
    @Test fun tools_areAppearanceSettingsSavedWords() =
        assertEquals(listOf(IdleTool.Appearance, IdleTool.Settings, IdleTool.SavedWords), IdleToolSpec.tools)

    @Test fun appearanceGlyph_followsTheChoice() {
        assertEquals(IdleToolIcon.HalfCircle, IdleToolSpec.icon(IdleTool.Appearance, KeyboardAppearance.System))
        assertEquals(IdleToolIcon.Sun, IdleToolSpec.icon(IdleTool.Appearance, KeyboardAppearance.Light))
        assertEquals(IdleToolIcon.Moon, IdleToolSpec.icon(IdleTool.Appearance, KeyboardAppearance.Dark))
        assertEquals(IdleToolIcon.Gear, IdleToolSpec.icon(IdleTool.Settings, KeyboardAppearance.Dark))
        assertEquals(IdleToolIcon.Pencil, IdleToolSpec.icon(IdleTool.SavedWords, KeyboardAppearance.Dark))
    }

    @Test fun labels_areTheShippedAppStrings() {
        assertEquals(R.string.settings_appearance, IdleToolSpec.label(IdleTool.Appearance))
        assertEquals(R.string.dashboard_tab_settings, IdleToolSpec.label(IdleTool.Settings))
        assertEquals(R.string.settings_custom_words, IdleToolSpec.label(IdleTool.SavedWords))
    }
}
