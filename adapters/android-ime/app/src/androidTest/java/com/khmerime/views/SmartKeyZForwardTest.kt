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

// Z takes the right part of the ✦ key's touch area. The keys' looks stay as they are.
@RunWith(AndroidJUnit4::class)
class SmartKeyZForwardTest {

    private class Row(val smart: GlassKeyView, val z: GlassKeyView, private val taps: IntArray) {
        fun counts(): Pair<Int, Int> = taps[0] to taps[1]
    }

    // ✦ is 160 px wide and Z 100 px, so the left part of ✦ is x < 100.
    private fun row(): Row {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val taps = IntArray(2)
        val smart = GlassKeyView(context, KeyboardKey("✦", KeyboardKeyAction.TogglePanel), onClick = { taps[0]++ })
        val z = GlassKeyView(context, KeyboardKey("z", KeyboardKeyAction.Insert, "z"), onClick = { taps[1]++ })
        val root = LinearLayout(context)
        root.addView(smart, LinearLayout.LayoutParams(160, 120))
        root.addView(z, LinearLayout.LayoutParams(100, 120))
        root.measure(
            View.MeasureSpec.makeMeasureSpec(260, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(120, View.MeasureSpec.EXACTLY),
        )
        root.layout(0, 0, 260, 120)
        smart.setOnTouchListener(TouchRegionForwarder(target = { z }, startX = { z.width.toFloat() }))
        return Row(smart, z, taps)
    }

    private fun tap(row: Row, x: Float, upX: Float = x) {
        val down = SystemClock.uptimeMillis()
        listOf(
            MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, x, 60f, 0),
            MotionEvent.obtain(down, down + 40, MotionEvent.ACTION_UP, upX, 60f, 0),
        ).forEach { event ->
            row.smart.dispatchTouchEvent(event)
            event.recycle()
        }
    }

    @Test
    fun tapOnTheRightPartOfTheSmartKey_typesZ_notSmart() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val r = row()
            tap(r, 130f)
            assertEquals(0 to 1, r.counts())
        }
    }

    @Test
    fun tapOnTheLeftPartOfTheSmartKey_isSmart() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val r = row()
            tap(r, 50f)
            assertEquals(1 to 0, r.counts())
        }
    }

    @Test
    fun touchOnTheZPartHoldsZNotSmart() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val r = row()
            val down = SystemClock.uptimeMillis()
            val event = MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, 130f, 60f, 0)
            r.smart.dispatchTouchEvent(event)
            event.recycle()
            assertEquals(true, r.z.isHeldForTest())
            assertEquals(false, r.smart.isHeldForTest())
            val cancel = MotionEvent.obtain(down, down + 10, MotionEvent.ACTION_CANCEL, 130f, 60f, 0)
            r.smart.dispatchTouchEvent(cancel)
            cancel.recycle()
            assertEquals(false, r.z.isHeldForTest())
        }
    }

    // Long-press on the Z part of ✦ is a long-press on Z: it inserts Z's hint and never taps ✦.
    @Test
    fun longPressOnTheZPart_insertsZsHint() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val hints = mutableListOf<String>()
        lateinit var r: Row
        val down = SystemClock.uptimeMillis()
        instrumentation.runOnMainSync {
            r = row()
            r.z.relabel(KeyboardKey("z", KeyboardKeyAction.Insert, "z", hint = "័"), false)
            r.z.onHintLongPress = { hints += it }
            val event = MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, 130f, 60f, 0)
            r.smart.dispatchTouchEvent(event)
            event.recycle()
        }
        Thread.sleep(600)
        instrumentation.runOnMainSync {
            val up = MotionEvent.obtain(down, down + 600, MotionEvent.ACTION_UP, 130f, 60f, 0)
            r.smart.dispatchTouchEvent(up)
            up.recycle()
        }
        assertEquals(listOf("័"), hints)
        assertEquals(0 to 0, r.counts())
    }

    // The pressed flag is protected; reflection reads it without widening the key's API.
    private fun GlassKeyView.isHeldForTest(): Boolean =
        GlassKeyView::class.java.getDeclaredMethod("isHeld").let {
            it.isAccessible = true
            it.invoke(this) as Boolean
        }
}
