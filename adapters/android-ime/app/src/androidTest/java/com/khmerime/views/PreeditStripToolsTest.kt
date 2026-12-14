package com.khmerime.views

import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.input.KeyboardAppearance
import com.khmerime.layout.IdleTool
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith

// A next-word row update re-shows the tools while a finger may be down on one. The pill keeps its
// views (so the touch and the press animation survive) and only follows the new appearance and tap.
@RunWith(AndroidJUnit4::class)
class PreeditStripToolsTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    private fun buttons(view: View): List<ImageView> = when (view) {
        is ImageView -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { buttons(view.getChildAt(it)) }
        else -> emptyList()
    }

    private fun onMain(block: () -> Unit) = InstrumentationRegistry.getInstrumentation().runOnMainSync(block)

    @Test
    fun showingToolsAgainKeepsTheSameViews() = onMain {
        val strip = PreeditStripView(context)
        strip.showIdleTools(KeyboardAppearance.System) {}
        val before = buttons(strip)

        strip.showIdleTools(KeyboardAppearance.System) {}

        val after = buttons(strip)
        assertEquals(3, after.size)
        before.zip(after).forEach { (a, b) -> assertSame(a, b) }
    }

    @Test
    fun aNewAppearanceChangesTheIconInPlace() = onMain {
        val strip = PreeditStripView(context)
        strip.showIdleTools(KeyboardAppearance.System) {}
        val before = buttons(strip)
        val halfCircle = before[0].drawable.constantState

        strip.showIdleTools(KeyboardAppearance.Dark) {}

        val after = buttons(strip)
        assertSame(before[0], after[0])
        assertNotEquals(halfCircle, after[0].drawable.constantState)
    }

    @Test
    fun theLatestTapHandlerReceivesTheTap() = onMain {
        val strip = PreeditStripView(context)
        val taps = mutableListOf<String>()
        strip.showIdleTools(KeyboardAppearance.System) { taps += "old:$it" }
        strip.showIdleTools(KeyboardAppearance.System) { taps += "new:$it" }

        buttons(strip)[1].performClick()

        assertEquals(listOf("new:${IdleTool.Settings}"), taps)
    }
}
