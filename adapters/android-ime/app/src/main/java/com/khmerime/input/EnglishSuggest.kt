package com.khmerime.input

// English-mode word completions from the Rust core (khmerime_core::english):
// the word being typed in, up to `limit` words out, most common first and cased
// like the input ("Th" → "The"). Stateless and fast enough for the main thread.
object EnglishSuggest {
    init {
        System.loadLibrary("khmerime_android_ime")
    }

    fun completions(typed: String, limit: Int = 3): List<String> {
        if (typed.isEmpty()) return emptyList()
        val joined = nativeCompletions(typed, limit)
        return if (joined.isEmpty()) emptyList() else joined.split('\n')
    }

    // The word being typed: the letters/apostrophes right before the cursor
    // (a leading quote mark is not part of the word).
    fun currentWord(textBeforeCursor: String): String =
        textBeforeCursor.takeLastWhile { it.isAsciiLetter() || it == '\'' }.trimStart('\'')

    private fun Char.isAsciiLetter() = this in 'a'..'z' || this in 'A'..'Z'

    private external fun nativeCompletions(typed: String, limit: Int): String
}
