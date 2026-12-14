package com.khmerime.input

import android.content.Context

// NextWordPreference
// ==================
// Persists whether the word row (row 2) offers next words (default on). Off leaves the row empty.

object NextWordPreference {

    private const val PREFS_NAME = "khmerime_settings"
    private const val KEY_NEXT_WORD = "next_word"

    fun isEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_NEXT_WORD, true)

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_NEXT_WORD, enabled)
            .apply()
    }
}
