package com.khmerime.views

import android.content.res.Configuration
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.input.KeyboardAppearance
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

    private fun toolTints(view: View): List<Int> = when (view) {
        is ImageView -> listOf(view.imageTintList!!.defaultColor)
        is ViewGroup -> (0 until view.childCount).flatMap { toolTints(view.getChildAt(it)) }
        else -> emptyList()
    }

    @Test
    fun viewsBuiltFromItDrawInThatMode() {
        fun toolColours(dark: Boolean): List<Int> {
            var colours = emptyList<Int>()
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                val strip = PreeditStripView(keyboardContext(base, dark))
                strip.showIdleTools(KeyboardAppearance.System) {}
                colours = toolTints(strip).distinct()
            }
            return colours
        }
        assertEquals(listOf(0xFFFFFFFF.toInt()), toolColours(dark = true))
        assertEquals(listOf(0xFF000000.toInt()), toolColours(dark = false))
    }

    // The window hands views the phone's configuration when the keyboard attaches; a view
    // built in the chosen mode must keep it (a phone in light mode left the idle row dark
    // on the dark keyboard).
    @Test
    fun windowConfigurationDoesNotOverrideTheChosenMode() {
        val phoneLight = Configuration(base.resources.configuration).apply {
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or Configuration.UI_MODE_NIGHT_NO
        }
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val strip = PreeditStripView(keyboardContext(base, dark = true))
            strip.showIdleTools(KeyboardAppearance.System) {}

            strip.dispatchConfigurationChanged(phoneLight)

            assertEquals(listOf(0xFFFFFFFF.toInt()), toolTints(strip).distinct())
        }
    }
}
