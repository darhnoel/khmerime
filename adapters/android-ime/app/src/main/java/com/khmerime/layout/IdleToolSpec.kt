package com.khmerime.layout

import androidx.annotation.StringRes
import com.khmerime.R
import com.khmerime.input.KeyboardAppearance

// IdleToolSpec
// ============
// The tools in the one pill on row 1 when the Khmer keyboard is idle, in order: appearance,
// settings, saved words. The appearance tool's icon shows the current choice (a half-filled
// circle for follow phone, a sun, a moon); the other two keep their icon.

enum class IdleTool { Appearance, Settings, SavedWords }

enum class IdleToolIcon { HalfCircle, Sun, Moon, Gear, Pencil }

object IdleToolSpec {
    val tools: List<IdleTool> = listOf(IdleTool.Appearance, IdleTool.Settings, IdleTool.SavedWords)

    fun icon(tool: IdleTool, appearance: KeyboardAppearance): IdleToolIcon = when (tool) {
        IdleTool.Appearance -> when (appearance) {
            KeyboardAppearance.System -> IdleToolIcon.HalfCircle
            KeyboardAppearance.Light -> IdleToolIcon.Sun
            KeyboardAppearance.Dark -> IdleToolIcon.Moon
        }
        IdleTool.Settings -> IdleToolIcon.Gear
        IdleTool.SavedWords -> IdleToolIcon.Pencil
    }

    // The app's own strings, used as each tool's accessibility label.
    @StringRes
    fun label(tool: IdleTool): Int = when (tool) {
        IdleTool.Appearance -> R.string.settings_appearance
        IdleTool.Settings -> R.string.dashboard_tab_settings
        IdleTool.SavedWords -> R.string.settings_custom_words
    }
}
