package com.khmerime.input

import com.google.gson.annotations.SerializedName

data class KhmerRenderState(
    val candidates: List<String> = emptyList(),
    // Parallel to `candidates`: true for a saved personal word (shown with a star).
    @SerializedName("candidate_personal") val candidatePersonal: List<Boolean> = emptyList(),
    @SerializedName("selected_index") val selectedIndex: Int? = null,
    val preedit: String = "",
    val segments: List<KhmerSegmentEntry> = emptyList(),
    @SerializedName("focused_segment_index") val focusedSegmentIndex: Int? = null,
    @SerializedName("commit_text") val commitText: String? = null,
    @SerializedName("segment_edit_active") val segmentEditActive: Boolean = false,
    @SerializedName("segment_edit_index") val segmentEditIndex: Int? = null,
    @SerializedName("phrase_candidates") val phraseCandidates: List<KhmerPhraseCandidate> = emptyList(),
    @SerializedName("selected_phrase_index") val selectedPhraseIndex: Int = 0,
    // Char index of the roman cursor; null when it sits at the end of the roman.
    @SerializedName("roman_cursor") val romanCursor: Int? = null,
)

data class KhmerSegmentEntry(
    val output: String = "",
    val input: String = "",
    val focused: Boolean = false,
)

data class KhmerPhraseCandidate(
    val text: String = "",
    val segments: List<KhmerSegmentEntry> = emptyList(),
    @SerializedName("from_model") val fromModel: Boolean = false,
    @SerializedName("lexicon_verified") val lexiconVerified: Boolean = true,
    // True when the phrase is a saved personal word (shown with a star).
    val personal: Boolean = false,
)
