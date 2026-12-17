package com.khmerime.emoji

// The emoji panel's sections in grid order, each with its button glyph and its English
// accessibility label (Khmer wording to be confirmed). `category` is the data file's name for it;
// Recent has none.
enum class EmojiSectionKind(val icon: String, val label: String, val category: String?) {
    Recent("🕘", "Recent", null),
    Smileys("😀", "Smileys & People", "smileys"),
    Animals("🐻", "Animals", "animals"),
    Food("🍔", "Food", "food"),
    Activities("⚽", "Activities", "activities"),
    Travel("🚗", "Travel", "travel"),
    Objects("💡", "Objects", "objects"),
    Symbols("❤️", "Symbols", "symbols"),
    Flags("🏳️", "Flags", "flags");

    companion object {
        val categories: List<EmojiSectionKind> = values().filter { it.category != null }

        fun forCategory(name: String): EmojiSectionKind? = categories.firstOrNull { it.category == name }
    }
}
