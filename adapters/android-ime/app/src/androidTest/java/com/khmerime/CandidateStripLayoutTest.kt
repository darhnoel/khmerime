package com.khmerime

import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.layout.QuickAccessSpec
import com.khmerime.views.SuggestionChipView
import com.khmerime.views.SuggestionStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CandidateStripLayoutTest {
    @Test
    fun candidateGroupsCenterWhenTheyFitWithoutChangingChipSpacing() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = LayoutInflater.from(context).inflate(R.layout.keyboard, null)
        val scroll = root.findViewById<HorizontalScrollView>(R.id.candidate_scroll)
        val strip = root.findViewById<LinearLayout>(R.id.candidate_strip)

        assertTrue("the scroll viewport must give sparse content the full row width", scroll.isFillViewport)
        assertEquals(Gravity.CENTER_HORIZONTAL, strip.gravity and Gravity.HORIZONTAL_GRAVITY_MASK)
    }

    // The idle digits take equal shares of the row: all ten lie inside a 360 dp (narrow phone) row,
    // so none needs a sideways scroll.
    @Test
    fun tenIdleDigitChipsFitA360dpRow() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val density = context.resources.displayMetrics.density
        val rowWidth = (360 * density).toInt()
        val root = LayoutInflater.from(context).inflate(R.layout.keyboard, null)
        val scroll = root.findViewById<HorizontalScrollView>(R.id.candidate_scroll)
        val strip = root.findViewById<LinearLayout>(R.id.candidate_strip)
        scroll.visibility = View.VISIBLE
        QuickAccessSpec.digits.forEach { digit ->
            val chip = SuggestionChipView(context)
            chip.equalShare = true
            chip.update(digit.displayText, SuggestionStyle.Plain) {}
            strip.addView(chip, SuggestionChipView.rowParams(equalShare = true, verticalMarginPx = (4 * density).toInt()))
        }

        root.measure(
            View.MeasureSpec.makeMeasureSpec(rowWidth, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
        )
        root.layout(0, 0, root.measuredWidth, root.measuredHeight)

        assertEquals(rowWidth, scroll.width)
        assertEquals("the digits fill the row, no more", rowWidth, strip.width)
        val chips = (0 until strip.childCount).map { strip.getChildAt(it) }
        assertEquals(10, chips.size)
        chips.forEach { assertTrue("a digit chip lies inside the row: ${it.left}..${it.right}", it.left >= 0 && it.right <= rowWidth) }
        assertEquals(rowWidth, chips.last().right)
    }
}
