package com.khmerime.emoji

// The emoji panel's sections in grid order, each with its button glyph and its English
// accessibility label (Khmer wording to be confirmed). `category` is the data file's name for it.
enum class EmojiSectionKind(val icon: String, val label: String, val category: String) {
    Smileys("😀", "Smileys & People", "smileys"),
    Animals("🐻", "Animals", "animals"),
    Food("🍔", "Food", "food"),
    Activities("⚽", "Activities", "activities"),
    Travel("🚗", "Travel", "travel"),
    Objects("💡", "Objects", "objects"),
    Symbols("❤️", "Symbols", "symbols"),
    Flags("🏳️", "Flags", "flags");

    companion object {
        val categories: List<EmojiSectionKind> = values().toList()

        fun forCategory(name: String): EmojiSectionKind? = categories.firstOrNull { it.category == name }
    }
}
