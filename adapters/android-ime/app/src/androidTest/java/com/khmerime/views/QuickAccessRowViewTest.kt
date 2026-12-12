package com.khmerime.views

import android.content.Context
import android.content.res.Configuration
import android.widget.LinearLayout
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.layout.QuickAccessSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

// The idle marks row (។ ៕ ៖ …) matches iOS CandidateRowView.showQuickAccess:
// plain 18-point characters on the glass, every mark visible, no chip behind.
@RunWith(AndroidJUnit4::class)
class QuickAccessRowViewTest {
    private fun context(night: Int): Context {
        val target = InstrumentationRegistry.getInstrumentation().targetContext
        val config = Configuration(target.resources.configuration).apply {
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
        }
        return target.createConfigurationContext(config)
    }

    @Test
    fun showsEveryMarkAsPlainEqualWidthText() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val row = QuickAccessRowView(context(Configuration.UI_MODE_NIGHT_NO))
            var picked: String? = null
            row.show(QuickAccessSpec.marks) { picked = it.commitText }
            val labels = (0 until row.childCount).map { row.getChildAt(it) as TextView }

            assertEquals(QuickAccessSpec.marks.map { it.displayText }, labels.map { it.text.toString() })
            labels.forEach { assertNull("no chip behind ${it.text}", it.background) }
            assertEquals(listOf(1f), labels.map { (it.layoutParams as LinearLayout.LayoutParams).weight }.distinct())
            assertEquals(listOf(0), labels.map { it.layoutParams.width }.distinct())
            assertEquals(
                listOf(18f),
                labels.map { it.textSize / (it.resources.displayMetrics.density * it.resources.configuration.fontScale) }.distinct(),
            )
            labels[0].performClick()
            assertEquals("។", picked)
        }
    }

    @Test
    fun textFollowsThemeSwitch() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val row = QuickAccessRowView(context(Configuration.UI_MODE_NIGHT_NO))
            row.show(QuickAccessSpec.marks) {}
            val labels = { (0 until row.childCount).map { (row.getChildAt(it) as TextView).currentTextColor } }
            assertEquals(listOf(0xFF111111.toInt()), labels().distinct())

            val dark = Configuration(row.resources.configuration).apply {
                uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or Configuration.UI_MODE_NIGHT_YES
            }
            row.dispatchConfigurationChanged(dark)
            assertEquals(listOf(0xFFFFFFFF.toInt()), labels().distinct())
        }
    }
}
