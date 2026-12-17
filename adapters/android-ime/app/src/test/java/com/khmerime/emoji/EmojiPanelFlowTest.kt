package com.khmerime.emoji

import com.khmerime.emoji.EmojiPanelEvent.Abc
import com.khmerime.emoji.EmojiPanelEvent.Back
import com.khmerime.emoji.EmojiPanelEvent.EmojiKey
import com.khmerime.emoji.EmojiPanelEvent.InputRestarted
import com.khmerime.emoji.EmojiPanelEvent.SearchBar
import com.khmerime.emoji.EmojiPanelMode.Closed
import com.khmerime.emoji.EmojiPanelMode.Panel
import com.khmerime.emoji.EmojiPanelMode.Search
import org.junit.Assert.assertEquals
import org.junit.Test

class EmojiPanelFlowTest {

    private fun after(vararg events: EmojiPanelEvent): EmojiPanelMode =
        events.fold(Closed) { mode, event -> EmojiPanelFlow.next(mode, event) }

    @Test
    fun emojiKey_opensThePanel() {
        assertEquals(Panel, after(EmojiKey))
    }

    @Test
    fun searchBar_opensSearch() {
        assertEquals(Search, after(EmojiKey, SearchBar))
    }

    @Test
    fun backOrEmojiKey_returnFromSearchToThePanel() {
        assertEquals(Panel, after(EmojiKey, SearchBar, Back))
        assertEquals(Panel, after(EmojiKey, SearchBar, EmojiKey))
    }

    @Test
    fun abc_closesThePanel() {
        assertEquals(Closed, after(EmojiKey, Abc))
    }

    @Test
    fun abcInSearch_isTheNumericLayersKey_andKeepsSearching() {
        assertEquals(Search, after(EmojiKey, SearchBar, Abc))
    }

    @Test
    fun inputRestart_closesFromAnyMode() {
        assertEquals(Closed, after(EmojiKey, InputRestarted))
        assertEquals(Closed, after(EmojiKey, SearchBar, InputRestarted))
        assertEquals(Closed, after(InputRestarted))
    }

    @Test
    fun closed_ignoresPanelOnlyEvents() {
        assertEquals(Closed, after(SearchBar))
        assertEquals(Closed, after(Back))
        assertEquals(Closed, after(Abc))
    }
}
