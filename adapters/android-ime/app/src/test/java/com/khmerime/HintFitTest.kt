package com.khmerime

import com.khmerime.layout.HintFit
import org.junit.Assert.assertEquals
import org.junit.Test

class HintFitTest {
    @Test fun aGlyphThatFits_keepsItsSize() = assertEquals(1f, HintFit.scale(10f, 10f, 20f, 15f))
    @Test fun aWideGlyph_shrinksToTheBoxWidth() = assertEquals(0.5f, HintFit.scale(40f, 10f, 20f, 15f))
    @Test fun aTallGlyph_shrinksToTheBoxHeight() = assertEquals(0.5f, HintFit.scale(10f, 30f, 20f, 15f))
    @Test fun box_isHalfTheWidthAndAThirdOfTheHeight() = assertEquals(20f to 15f, HintFit.box(40f, 45f))
    @Test fun aNonPositiveGlyph_keepsItsSize() = assertEquals(1f, HintFit.scale(0f, -3f, 20f, 15f))
}
