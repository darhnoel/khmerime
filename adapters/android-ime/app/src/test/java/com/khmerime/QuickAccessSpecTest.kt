package com.khmerime

import com.khmerime.layout.QuickAccessSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class QuickAccessSpecTest {
    @Test
    fun khmerQuickAccessOwnsExactDigits() {
        assertEquals("១២៣៤៥៦៧៨៩០", QuickAccessSpec.digits.joinToString("") { it.commitText })
    }

    @Test fun keyMarks_areInKeyOrder_withBareCommitText() {
        assertEquals(
            listOf("។", "៕", "៖", "ៈ", "ៗ", "៘", "៚", "៛", "៊", "័", "៌", "៍", "៏", "៎", "៑", "៙"),
            QuickAccessSpec.keyMarks.map { it.commitText },
        )
    }

    @Test fun keyMarks_combiningMarksShowOneDottedCircle() {
        assertEquals("◌៊", QuickAccessSpec.keyMarks[8].displayText)
        assertEquals("◌័", QuickAccessSpec.keyMarks[9].displayText)
        assertEquals("។", QuickAccessSpec.keyMarks[0].displayText)
    }

    @Test fun keyMarks_allHaveAccessibilityLabels() {
        assertTrue(QuickAccessSpec.keyMarks.all { !it.accessibilityLabel.isNullOrBlank() })
    }
}
