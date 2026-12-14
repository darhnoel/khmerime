package com.khmerime.views

import android.content.Context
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

// The idle tool icons must follow a light→dark switch that arrives after the pill was built.
@RunWith(AndroidJUnit4::class)
class PreeditStripThemeTest {
    private fun config(base: Context, night: Int) = Configuration(base.resources.configuration).apply {
        uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
    }

    private fun toolTints(view: View): List<Int> = when (view) {
        is ImageView -> listOf(view.imageTintList!!.defaultColor)
        is ViewGroup -> (0 until view.childCount).flatMap { toolTints(view.getChildAt(it)) }
        else -> emptyList()
    }

    @Test
    fun idleToolIconsTurnWhiteWhenThemeSwitchesToDark() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val target = instrumentation.targetContext
        val light = target.createConfigurationContext(config(target, Configuration.UI_MODE_NIGHT_NO))

        instrumentation.runOnMainSync {
            val strip = PreeditStripView(light)
            strip.showIdleTools(KeyboardAppearance.System) {}
            assertEquals(listOf(0xFF000000.toInt()), toolTints(strip).distinct())

            strip.dispatchConfigurationChanged(config(target, Configuration.UI_MODE_NIGHT_YES))

            assertEquals(listOf(0xFFFFFFFF.toInt()), toolTints(strip).distinct())
        }
    }
}
