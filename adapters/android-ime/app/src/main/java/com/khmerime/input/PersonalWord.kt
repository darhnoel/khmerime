package com.khmerime.input

import com.google.gson.annotations.SerializedName

// A saved personal word: the roman the person types and the Khmer they want for it. The words
// file stores one `roman<TAB>khmer` per line, oldest first.
data class PersonalWord(val roman: String, val khmer: String)

// What the spelling screen opens on. `segmentIndex` is null when the whole composition is spelled.
data class SpellTarget(
    @SerializedName("segment_index") val segmentIndex: Int? = null,
    val roman: String = "",
    val initial: String = "",
)
