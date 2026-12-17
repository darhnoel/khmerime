package com.khmerime.emoji

// EmojiRecents
// ============
// The Recent section: most recent first, no emoji twice, at most three grid rows.
object EmojiRecents {
    const val MAX = 24

    fun adding(emoji: String, to: List<String>): List<String> =
        (listOf(emoji) + to.filter { it != emoji }).take(MAX)

    // One emoji per line (an emoji never holds a line break).
    fun serialize(recents: List<String>): String = recents.joinToString("\n")

    fun parse(text: String): List<String> = text.split('\n').filter { it.isNotBlank() }.take(MAX)
}
