package com.khmerime.input

import android.content.Context

// KeyboardAppearance
// ==================
// The user's light/dark choice for the keyboard: follow the phone (default), always light,
// or always dark. Stored next to the Smart mode choice; the keyboard reads it each time it
// opens. Mirrors the iOS KeyboardAppearancePreference.

enum class KeyboardAppearance(val key: String) {
    System("system"),
    Light("light"),
    Dark("dark");

    fun isDark(systemDark: Boolean): Boolean = when (this) {
        System -> systemDark
        Light -> false
        Dark -> true
    }

    companion object {
        // A missing value, or one written by a newer version, follows the phone.
        fun fromKey(key: String?): KeyboardAppearance = entries.firstOrNull { it.key == key } ?: System
    }
}

// The ◐ tool's tap: follow phone → light → dark → follow phone.
fun KeyboardAppearance.next(): KeyboardAppearance = when (this) {
    KeyboardAppearance.System -> KeyboardAppearance.Light
    KeyboardAppearance.Light -> KeyboardAppearance.Dark
    KeyboardAppearance.Dark -> KeyboardAppearance.System
}

object KeyboardAppearancePreference {

    private const val PREFS_NAME = "khmerime_settings"
    private const val KEY_APPEARANCE = "keyboard_appearance"

    fun get(context: Context): KeyboardAppearance =
        KeyboardAppearance.fromKey(
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).getString(KEY_APPEARANCE, null),
        )

    fun set(context: Context, value: KeyboardAppearance) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_APPEARANCE, value.key)
            .apply()
    }
}
