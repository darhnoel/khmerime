package com.khmerime.emoji

import android.content.Context

// Keeps the Recent list in the keyboard's own preferences.
object EmojiRecentsPreference {

    private const val PREFS_NAME = "khmerime_settings"
    private const val KEY_RECENTS = "emoji_recents"

    fun get(context: Context): List<String> =
        EmojiRecents.parse(prefs(context).getString(KEY_RECENTS, "") ?: "")

    fun set(context: Context, recents: List<String>) {
        prefs(context).edit().putString(KEY_RECENTS, EmojiRecents.serialize(recents)).apply()
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
}
