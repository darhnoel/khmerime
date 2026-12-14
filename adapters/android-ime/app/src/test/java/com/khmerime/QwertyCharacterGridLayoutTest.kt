package com.khmerime

import com.khmerime.layout.QwertyCharacterGridLayout
import org.junit.Assert.assertEquals
import org.junit.Test

// Mirrors the iOS QwertyCharacterGridLayout struct: constant letter-key width across
// all three rows, row 2 (asdfghjkl) centered with side insets, row 3 with wide edge
// controls. These are the geometry numbers that produce the staggered iOS look.
class QwertyCharacterGridLayoutTest {

    // Row 1 is the baseline: 10 letter keys + 9 inter-key gaps exactly fill the width.
    @Test
    fun characterKeyWidthFillsTenKeysAndNineGaps() {
        val layout = QwertyCharacterGridLayout(availableWidth = 360f, spacing = 6f)
        // (360 - 6*9) / 10 = (360 - 54) / 10 = 30.6
        assertEquals(30.6f, layout.characterKeyWidth, 0.001f)
    }

    // Row 2 (asdfghjkl) keeps the SAME 9 constant-width keys but centers them:
    // the leftover width splits evenly into a leading + trailing side inset.
    @Test
    fun row2SideInsetCentersNineConstantWidthKeys() {
        val layout = QwertyCharacterGridLayout(availableWidth = 360f, spacing = 6f)
        // keyW=30.6; row2 content = 30.6*9 + 6*8 = 275.4 + 48 = 323.4; leftover = 36.6; ÷2 = 18.3
        assertEquals(18.3f, layout.row2SideInset, 0.001f)
    }

    // Row 3 (✦ + 7 letters + ⌫): the two edge controls each widen to fill the space
    // left around 7 constant-width letters (and their 8 gaps), split evenly.
    @Test
    fun row3ControlWidthFillsAroundSevenLetters() {
        val layout = QwertyCharacterGridLayout(availableWidth = 360f, spacing = 6f)
        // keyW=30.6; (360 - 30.6*7 - 6*8) / 2 = (360 - 214.2 - 48) / 2 = 97.8 / 2 = 48.9
        assertEquals(48.9f, layout.row3ControlWidth, 0.001f)
    }

    // The ✦ key answers only taps in its left part: one letter-key width from its left edge.
    @Test
    fun smartKey_touchWidth_isOneLetterKey() {
        listOf(360f to 30.6f, 411f to 35.7f).forEach { (row, letter) ->
            val layout = QwertyCharacterGridLayout(availableWidth = row, spacing = 6f)
            assertEquals(letter, layout.smartKeyTouchWidth, 0.001f)
            assertEquals(layout.characterKeyWidth, layout.smartKeyTouchWidth, 0.0001f)
        }
    }

    // Z answers the rest of the ✦ key and the gap between ✦ and Z.
    @Test
    fun zForwardRegion_coversTheRestOfTheSmartKeyAndTheGap() {
        // 360: keyW 30.6, control 48.9, so the region is [30.6, 48.9 + 6) = [30.6, 54.9)
        val narrow = QwertyCharacterGridLayout(availableWidth = 360f, spacing = 6f)
        assertEquals(30.6f, narrow.zForwardStart, 0.001f)
        assertEquals(54.9f, narrow.zForwardEnd, 0.001f)
        // 411: keyW 35.7, control 56.55, so the region is [35.7, 62.55)
        val wide = QwertyCharacterGridLayout(availableWidth = 411f, spacing = 6f)
        assertEquals(35.7f, wide.zForwardStart, 0.001f)
        assertEquals(62.55f, wide.zForwardEnd, 0.001f)
    }
}
