package com.khmerime.emoji

// What the key area shows: the keyboard, the emoji panel, or the emoji search (letter keys
// typing the query).
enum class EmojiPanelMode { Closed, Panel, Search }

enum class EmojiPanelEvent {
    // ☺ in the bottom row.
    EmojiKey,
    // A tap on the panel's search bar.
    SearchBar,
    // ‹ beside the search field.
    Back,
    // The panel's ABC key (in search, the 123 layer's ABC is a layer switch only).
    Abc,
    // The keyboard hid, the field changed or lost focus, or the input view was rebuilt.
    InputRestarted,
}

// EmojiPanelFlow
// ==============
// ☺ opens the panel; the search bar opens search; ‹ or ☺ go back to the panel; ABC closes it;
// any restart of the input closes it.
object EmojiPanelFlow {
    fun next(mode: EmojiPanelMode, event: EmojiPanelEvent): EmojiPanelMode = when (event) {
        EmojiPanelEvent.InputRestarted -> EmojiPanelMode.Closed
        EmojiPanelEvent.EmojiKey -> EmojiPanelMode.Panel
        EmojiPanelEvent.SearchBar -> if (mode == EmojiPanelMode.Panel) EmojiPanelMode.Search else mode
        EmojiPanelEvent.Back -> if (mode == EmojiPanelMode.Search) EmojiPanelMode.Panel else mode
        EmojiPanelEvent.Abc -> if (mode == EmojiPanelMode.Panel) EmojiPanelMode.Closed else mode
    }
}
