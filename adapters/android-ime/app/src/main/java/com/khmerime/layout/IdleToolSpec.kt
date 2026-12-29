package com.khmerime.layout

import androidx.annotation.StringRes
import com.khmerime.R
import com.khmerime.input.KeyboardAppearance

// IdleToolSpec
// ============
// The tools in the one pill on row 1 when the keyboard is idle, in order: globe (next
// keyboard), appearance, settings, saved words. The appearance tool's icon shows the current
// choice (a half-filled circle for follow phone, a sun, a moon); the others keep their icon.
// A build with voice typing adds the microphone at the end.

enum class IdleTool { Globe, Appearance, Settings, SavedWords, Voice }

enum class IdleToolIcon { Globe, HalfCircle, Sun, Moon, Gear, Pencil, Microphone }

object IdleToolSpec {
    private val base = listOf(IdleTool.Globe, IdleTool.Appearance, IdleTool.Settings, IdleTool.SavedWords)

    fun tools(voice: Boolean): List<IdleTool> = if (voice) base + IdleTool.Voice else base

    fun icon(tool: IdleTool, appearance: KeyboardAppearance): IdleToolIcon = when (tool) {
        IdleTool.Globe -> IdleToolIcon.Globe
        IdleTool.Appearance -> when (appearance) {
            KeyboardAppearance.System -> IdleToolIcon.HalfCircle
            KeyboardAppearance.Light -> IdleToolIcon.Sun
            KeyboardAppearance.Dark -> IdleToolIcon.Moon
        }
        IdleTool.Settings -> IdleToolIcon.Gear
        IdleTool.SavedWords -> IdleToolIcon.Pencil
        IdleTool.Voice -> IdleToolIcon.Microphone
    }

    // The app's own strings, used as each tool's accessibility label.
    @StringRes
    fun label(tool: IdleTool): Int = when (tool) {
        IdleTool.Globe -> R.string.keyboard_next
        IdleTool.Appearance -> R.string.settings_appearance
        IdleTool.Settings -> R.string.dashboard_tab_settings
        IdleTool.SavedWords -> R.string.settings_custom_words
        IdleTool.Voice -> R.string.voice_start
    }
}
