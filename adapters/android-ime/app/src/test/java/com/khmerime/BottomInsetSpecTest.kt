package com.khmerime

import com.khmerime.layout.BottomInsetSpec
import org.junit.Assert.assertEquals
import org.junit.Test

class BottomInsetSpecTest {
    @Test fun firstBuild_usesTheBestCurrentInset() =
        assertEquals(63, BottomInsetSpec.spacerHeight(minimum = 31, current = 63, lastApplied = null))

    @Test fun firstBuild_neverFallsBelowTheMinimum() =
        assertEquals(31, BottomInsetSpec.spacerHeight(minimum = 31, current = 0, lastApplied = null))

    @Test fun rebuild_startsAtTheHeightTheReplacedViewLastHad() =
        assertEquals(126, BottomInsetSpec.spacerHeight(minimum = 31, current = 63, lastApplied = 126))

    // A bottom inset that shrinks (gesture navigation after 3-button) is not held at the old size.
    @Test fun rebuild_followsAShrinkingInset() =
        assertEquals(63, BottomInsetSpec.spacerHeight(minimum = 31, current = 126, lastApplied = 63))

    // The resource fallback for an unattached view (portrait height) does not override the last view.
    @Test fun rebuild_ignoresTheCurrentFallback() =
        assertEquals(31, BottomInsetSpec.spacerHeight(minimum = 31, current = 126, lastApplied = 31))
}
