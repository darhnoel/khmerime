package com.khmerime.input

import com.google.gson.Gson
import com.google.gson.annotations.SerializedName

// NextWordRow
// ===========
// The next-word row the Rust session builds, parsed from its JSON:
// `{"kind":"start"|"next"|"digits","items":[{"text":"…","learned":true}]}`. `items` is empty
// exactly when the kind is Digits.

enum class NextWordKind {
    @SerializedName("start") Start,
    @SerializedName("next") Next,
    @SerializedName("digits") Digits,
}

// One word in the row. `learned` is true when it comes from the person's own pairs.
data class NextWordItem(
    val text: String = "",
    val learned: Boolean = false,
)

data class NextWordRow(
    val kind: NextWordKind = NextWordKind.Digits,
    val items: List<NextWordItem> = emptyList(),
) {
    companion object {
        private val gson = Gson()

        fun parse(json: String): NextWordRow = gson.fromJson(json, NextWordRow::class.java)
    }
}

// A learned pair removed by KhmerImeSession.forgetLearned, kept so Undo can restore it.
// `previous` is "<s>" for a learned opener.
data class ForgottenPair(
    val previous: String,
    val word: String,
    val count: Int,
) {
    fun toJson(): String = gson.toJson(this)

    companion object {
        private val gson = Gson()

        // The empty string the bridge sends when nothing was forgotten gives null.
        fun parse(json: String): ForgottenPair? =
            if (json.isEmpty()) null else gson.fromJson(json, ForgottenPair::class.java)
    }
}
