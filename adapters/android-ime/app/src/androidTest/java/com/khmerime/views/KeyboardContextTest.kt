package com.khmerime.views

import android.content.res.Configuration
import android.view.ViewGroup
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.layout.QuickAccessSpec
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

// The keyboard's light/dark setting works by building every keyboard view from a context
// whose night mode is forced, whatever the phone is set to.
@RunWith(AndroidJUnit4::class)
class KeyboardContextTest {
    private val base = InstrumentationRegistry.getInstrumentation().targetContext

    private fun nightBits(dark: Boolean) =
        keyboardContext(base, dark).resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK

    @Test
    fun darkContextReportsNightMode() {
        assertEquals(Configuration.UI_MODE_NIGHT_YES, nightBits(dark = true))
        assertEquals(Configuration.UI_MODE_NIGHT_NO, nightBits(dark = false))
    }

    @Test
    fun viewsBuiltFromItDrawInThatMode() {
        fun digitColours(dark: Boolean): List<Int> {
            var colours = emptyList<Int>()
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                val strip = PreeditStripView(keyboardContext(base, dark))
                strip.showIdleShortcuts(QuickAccessSpec.digits) {}
                val row = strip.getChildAt(1) as ViewGroup
                colours = (0 until row.childCount).map { (row.getChildAt(it) as TextView).currentTextColor }.distinct()
            }
            return colours
        }
        assertEquals(listOf(0xFFFFFFFF.toInt()), digitColours(dark = true))
        assertEquals(listOf(0xFF111111.toInt()), digitColours(dark = false))
    }

    // The window hands views the phone's configuration when the keyboard attaches; a view
    // built in the chosen mode must keep it (a phone in light mode left the digit row dark
    // on the dark keyboard).
    @Test
    fun windowConfigurationDoesNotOverrideTheChosenMode() {
        val phoneLight = Configuration(base.resources.configuration).apply {
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or Configuration.UI_MODE_NIGHT_NO
        }
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val strip = PreeditStripView(keyboardContext(base, dark = true))
            strip.showIdleShortcuts(QuickAccessSpec.digits) {}
            val row = QuickAccessRowView(keyboardContext(base, dark = true))
            row.show(QuickAccessSpec.marks) {}

            strip.dispatchConfigurationChanged(phoneLight)
            row.dispatchConfigurationChanged(phoneLight)

            val digits = strip.getChildAt(1) as ViewGroup
            assertEquals(
                listOf(0xFFFFFFFF.toInt()),
                (0 until digits.childCount).map { (digits.getChildAt(it) as TextView).currentTextColor }.distinct(),
            )
            assertEquals(
                listOf(0xFFFFFFFF.toInt()),
                (0 until row.childCount).map { (row.getChildAt(it) as TextView).currentTextColor }.distinct(),
            )
        }
    }
}
