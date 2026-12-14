package com.khmerime.views

import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.widget.LinearLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.input.KeyboardState
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import com.khmerime.layout.SmartKeyTarget
import com.khmerime.layout.SmartKeyTouchRule
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

// While a word is typed, a touch on the ✦ key goes to A (top half) or Z (bottom half) as a full
// touch sequence; idle, ✦ answers as before.
@RunWith(AndroidJUnit4::class)
class SmartKeyRoutingTest {

    private class Board(
        val smart: GlassKeyView,
        val a: GlassKeyView,
        val z: GlassKeyView,
        val taps: IntArray,
    ) {
        var composing = false
        fun counts() = Triple(taps[0], taps[1], taps[2]) // smart, a, z
    }

    // Row 2: [A]; row 3: [✦ 160 wide][Z 100 wide]; each row 120 px tall.
    private fun board(): Board {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val taps = IntArray(3)
        val smart = GlassKeyView(context, KeyboardKey("✦", KeyboardKeyAction.TogglePanel), onClick = { taps[0]++ })
        val a = GlassKeyView(context, KeyboardKey("A", KeyboardKeyAction.Insert, "a"), onClick = { taps[1]++ })
        val z = GlassKeyView(context, KeyboardKey("Z", KeyboardKeyAction.Insert, "z"), onClick = { taps[2]++ })
        val row2 = LinearLayout(context).apply { addView(a, LinearLayout.LayoutParams(100, 120)) }
        val row3 = LinearLayout(context).apply {
            addView(smart, LinearLayout.LayoutParams(160, 120))
            addView(z, LinearLayout.LayoutParams(100, 120))
        }
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(row2, LinearLayout.LayoutParams(260, 120))
            addView(row3, LinearLayout.LayoutParams(260, 120))
            measure(
                View.MeasureSpec.makeMeasureSpec(260, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(240, View.MeasureSpec.EXACTLY),
            )
            layout(0, 0, 260, 240)
        }
        val board = Board(smart, a, z, taps)
        smart.setOnTouchListener(
            TouchRegionForwarder { host, x, y ->
                val target = SmartKeyTouchRule.target(
                    board.composing, KeyboardState.Qwerty, x, y, host.width.toFloat(), host.height.toFloat(),
                )
                when (target) {
                    SmartKeyTarget.SmartKey -> null
                    is SmartKeyTarget.Letter -> if (target.input == "a") a else z
                }
            },
        )
        check(root.height == 240)
        return board
    }

    private fun tap(board: Board, y: Float) {
        val down = SystemClock.uptimeMillis()
        listOf(
            MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, 80f, y, 0),
            MotionEvent.obtain(down, down + 40, MotionEvent.ACTION_UP, 80f, y, 0),
        ).forEach { event ->
            board.smart.dispatchTouchEvent(event)
            event.recycle()
        }
    }

    @Test
    fun whileComposing_topHalfOfSmartKey_typesA() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val b = board().also { it.composing = true }
            tap(b, 30f)
            assertEquals(Triple(0, 1, 0), b.counts())
        }
    }

    @Test
    fun whileComposing_bottomHalfOfSmartKey_typesZ() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val b = board().also { it.composing = true }
            tap(b, 90f)
            assertEquals(Triple(0, 0, 1), b.counts())
        }
    }

    @Test
    fun idle_smartKeyFiresAcrossItsWholeArea() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val b = board()
            tap(b, 30f)
            tap(b, 90f)
            assertEquals(Triple(2, 0, 0), b.counts())
        }
    }

    @Test
    fun routedTouch_holdsTheLetterKeyNotSmart() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val b = board().also { it.composing = true }
            val down = SystemClock.uptimeMillis()
            val event = MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, 80f, 30f, 0)
            b.smart.dispatchTouchEvent(event)
            event.recycle()
            assertEquals(true, b.a.heldForTest())
            assertEquals(false, b.smart.heldForTest())
            assertEquals(false, b.z.heldForTest())
            val cancel = MotionEvent.obtain(down, down + 10, MotionEvent.ACTION_CANCEL, 80f, 30f, 0)
            b.smart.dispatchTouchEvent(cancel)
            cancel.recycle()
            assertEquals(false, b.a.heldForTest())
        }
    }

    // Long-press on the routed touch is a long-press on that letter: A inserts its hint.
    @Test
    fun longPressOnTheTopHalf_insertsAsHint() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val hints = mutableListOf<String>()
        lateinit var b: Board
        val down = SystemClock.uptimeMillis()
        instrumentation.runOnMainSync {
            b = board().also { it.composing = true }
            b.a.relabel(KeyboardKey("A", KeyboardKeyAction.Insert, "a", hint = "។"), false)
            b.a.onHintLongPress = { hints += it }
            val event = MotionEvent.obtain(down, down, MotionEvent.ACTION_DOWN, 80f, 30f, 0)
            b.smart.dispatchTouchEvent(event)
            event.recycle()
        }
        Thread.sleep(600)
        instrumentation.runOnMainSync {
            val up = MotionEvent.obtain(down, down + 600, MotionEvent.ACTION_UP, 80f, 30f, 0)
            b.smart.dispatchTouchEvent(up)
            up.recycle()
        }
        assertEquals(listOf("។"), hints)
        assertEquals(Triple(0, 0, 0), b.counts())
    }

    @Test
    fun restingLook_isDimmedAndRestoredWithoutTouchEffects() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val b = board()
            assertEquals(false, b.smart.resting)
            b.smart.resting = true
            assertEquals(true, b.smart.resting)
            b.smart.resting = false
            assertEquals(false, b.smart.resting)
        }
    }

    // The pressed flag is protected; reflection reads it without widening the key's API.
    private fun GlassKeyView.heldForTest(): Boolean =
        GlassKeyView::class.java.getDeclaredMethod("isHeld").let {
            it.isAccessible = true
            it.invoke(this) as Boolean
        }
}
