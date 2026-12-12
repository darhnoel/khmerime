package com.khmerime.views

import android.content.Context
import android.content.res.Configuration
import android.view.ViewGroup
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.layout.QuickAccessSpec
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

// The idle digit row (១ ២ ៣ … ០) must follow a light→dark switch that arrives
// after its labels were filled in; it once stayed black on the dark keyboard.
@RunWith(AndroidJUnit4::class)
class PreeditStripThemeTest {
    private fun config(base: Context, night: Int) = Configuration(base.resources.configuration).apply {
        uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
    }

    @Test
    fun idleDigitsTurnWhiteWhenThemeSwitchesToDark() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val target = instrumentation.targetContext
        val light = target.createConfigurationContext(config(target, Configuration.UI_MODE_NIGHT_NO))

        instrumentation.runOnMainSync {
            val strip = PreeditStripView(light)
            strip.showIdleShortcuts(QuickAccessSpec.digits) {}
            val khmerRow = strip.getChildAt(1) as ViewGroup
            val labels = { (0 until khmerRow.childCount).map { khmerRow.getChildAt(it) as TextView } }
            assertEquals(listOf(0xFF111111.toInt()), labels().map { it.currentTextColor }.distinct())

            strip.dispatchConfigurationChanged(config(target, Configuration.UI_MODE_NIGHT_YES))

            assertEquals(listOf(0xFFFFFFFF.toInt()), labels().map { it.currentTextColor }.distinct())
            assertEquals(0xFFAAAAAA.toInt(), (strip.getChildAt(0) as TextView).currentTextColor)
        }
    }
}
