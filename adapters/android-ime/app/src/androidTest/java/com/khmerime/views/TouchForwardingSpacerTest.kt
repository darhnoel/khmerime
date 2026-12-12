package com.khmerime.views

import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.widget.LinearLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

// The blank margins beside the A–L row used to swallow taps. A tap there now
// types the neighbouring key; a press that drags far away still cancels.
@RunWith(AndroidJUnit4::class)
class TouchForwardingSpacerTest {

    private fun tap(view: View, x: Float, y: Float, upX: Float = x) {
        val down = SystemClock.uptimeMillis()
        listOf(
            MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, x, y, 0),
            MotionEvent.obtain(down, down + 40, MotionEvent.ACTION_UP, upX, y, 0),
        ).forEach { event ->
            view.dispatchTouchEvent(event)
            event.recycle()
        }
    }

    private fun row(onA: () -> Unit): Pair<LinearLayout, View> {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val row = LinearLayout(context)
        lateinit var keyA: GlassKeyView
        val spacer = TouchForwardingSpacer(context) { keyA }
        keyA = GlassKeyView(context, KeyboardKey("A", KeyboardKeyAction.Insert, "a"), onClick = onA)
        row.addView(spacer, LinearLayout.LayoutParams(0, 120, 0.5f))
        row.addView(keyA, LinearLayout.LayoutParams(0, 120, 1f))
        row.measure(
            View.MeasureSpec.makeMeasureSpec(300, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(120, View.MeasureSpec.EXACTLY),
        )
        row.layout(0, 0, 300, 120)
        return row to spacer
    }

    @Test
    fun tapInTheMarginTypesTheNeighbouringKey() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            var taps = 0
            val (_, spacer) = row { taps++ }
            tap(spacer, 20f, 60f)
            assertEquals(1, taps)
        }
    }

    @Test
    fun pressThatDragsFarAwayStillCancels() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            var taps = 0
            val (_, spacer) = row { taps++ }
            tap(spacer, 20f, 60f, upX = 20f + 600f)
            assertEquals(0, taps)
        }
    }
}
