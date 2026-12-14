package com.khmerime

import com.khmerime.layout.BottomInsetSpec
import org.junit.Assert.assertEquals
import org.junit.Test

class BottomInsetSpecTest {
    @Test fun firstBuild_usesTheBestCurrentInset() =
        assertEquals(63, BottomInsetSpec.spacerHeight(minimum = 31, current = 63, remembered = 0))

    @Test fun rebuild_startsAtTheInsetTheLastViewReceived() =
        assertEquals(126, BottomInsetSpec.spacerHeight(minimum = 31, current = 63, remembered = 126))

    @Test fun neverFallsBelowTheMinimum() =
        assertEquals(31, BottomInsetSpec.spacerHeight(minimum = 31, current = 0, remembered = 0))
}
