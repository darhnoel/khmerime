package com.khmerime.input

import com.google.gson.Gson
import com.google.gson.annotations.SerializedName

// KhmerSpellEditor
// ================
// JNI wrapper around the Rust SpellEditor (crates/spell), the on-screen spelling keyboard for
// personal words. The Rust object is heap-allocated; its address is stored in `nativeHandle` and
// freed by close(). Every call returns the editor's new SpellSnapshot parsed from JSON.
// Tabs are Ints: 0 Consonants, 1 Vowels, 2 Others.

class KhmerSpellEditor(initial: String) : AutoCloseable {

    private var nativeHandle: Long = nativeCreate(initial)

    fun snapshot(): SpellSnapshot = parse(nativeSnapshot(nativeHandle))
    fun press(text: String): SpellSnapshot = parse(nativePress(nativeHandle, text))
    fun toggleCoeng(): SpellSnapshot = parse(nativeToggleCoeng(nativeHandle))
    fun backspace(): SpellSnapshot = parse(nativeBackspace(nativeHandle))
    fun setTab(tab: Int): SpellSnapshot = parse(nativeSetTab(nativeHandle, tab))
    fun setCursor(index: Int): SpellSnapshot = parse(nativeSetCursor(nativeHandle, index))
    fun selectSyllable(index: Int): SpellSnapshot = parse(nativeSelectSyllable(nativeHandle, index))
    fun selectPart(index: Int): SpellSnapshot = parse(nativeSelectPart(nativeHandle, index))
    fun clearSelection(): SpellSnapshot = parse(nativeClearSelection(nativeHandle))

    override fun close() {
        if (nativeHandle != 0L) {
            nativeDestroy(nativeHandle)
            nativeHandle = 0L
        }
    }

    private external fun nativeCreate(initial: String): Long
    private external fun nativeDestroy(handle: Long)
    private external fun nativeSnapshot(handle: Long): String
    private external fun nativePress(handle: Long, text: String): String
    private external fun nativeToggleCoeng(handle: Long): String
    private external fun nativeBackspace(handle: Long): String
    private external fun nativeSetTab(handle: Long, tab: Int): String
    private external fun nativeSetCursor(handle: Long, index: Int): String
    private external fun nativeSelectSyllable(handle: Long, index: Int): String
    private external fun nativeSelectPart(handle: Long, index: Int): String
    private external fun nativeClearSelection(handle: Long): String

    companion object {
        init {
            System.loadLibrary("khmerime_android_ime")
        }

        private val gson = Gson()

        // The key rows of one tab, top to bottom.
        fun layout(tab: Int): List<List<SpellKey>> =
            gson.fromJson(nativeLayout(tab), Array<Array<SpellKey>>::class.java)
                .map { row -> row.toList() }

        @JvmStatic
        private external fun nativeLayout(tab: Int): String

        private fun parse(json: String): SpellSnapshot = gson.fromJson(json, SpellSnapshot::class.java)
    }
}

// One keycap. `kind` is "text" (insert `text`), "coeng" or "backspace" (no `text`); `width` is in
// columns of the row.
data class SpellKey(
    val text: String? = null,
    val kind: String = "text",
    val width: Int = 1,
)

data class SpellSyllable(
    val start: Int = 0,
    val end: Int = 0,
    val text: String = "",
)

data class SpellSnapshot(
    val text: String = "",
    val cursor: Int = 0,
    val tab: Int = 0,
    @SerializedName("coeng_armed") val coengArmed: Boolean = false,
    val syllables: List<SpellSyllable> = emptyList(),
    @SerializedName("selected_syllable") val selectedSyllable: Int? = null,
    val parts: List<String> = emptyList(),
    @SerializedName("selected_part") val selectedPart: Int? = null,
    @SerializedName("can_save") val canSave: Boolean = false,
)
