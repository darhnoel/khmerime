package com.khmerime.views

import android.graphics.Rect
import android.os.SystemClock
import android.view.MotionEvent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.khmerime.layout.KeyboardKey
import com.khmerime.layout.KeyboardKeyAction
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class GlassKeyViewTouchTest {
    @Test
    fun visualSpacingDoesNotShrinkTheTouchCell() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()

        instrumentation.runOnMainSync {
            val view = GlassKeyView(
                context = instrumentation.targetContext,
                key = KeyboardKey("A", KeyboardKeyAction.Insert, "a"),
                onClick = {},
            ).apply {
                layout(0, 0, 100, 100)
            }
            val visualBounds = Rect()

            view.copyVisualBounds(visualBounds)

            val inset = (2 * view.resources.displayMetrics.density).toInt()
            assertEquals(Rect(inset, inset, 100 - inset, 100 - inset), visualBounds)
            assertEquals("touch cell still reaches its neighbour", 100, view.width)
        }
    }

    @Test
    fun touchDownPerformsOneKeyboardHaptic() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()

        instrumentation.runOnMainSync {
            var haptics = 0
            val view = object : GlassKeyView(
                context = instrumentation.targetContext,
                key = KeyboardKey("A", KeyboardKeyAction.Insert, "a"),
                onClick = {},
            ) {
                override fun performKeyPressHaptic() {
                    haptics += 1
                }
            }.apply {
                layout(0, 0, 100, 100)
            }
            val downTime = SystemClock.uptimeMillis()
            val down = MotionEvent.obtain(
                downTime,
                downTime,
                MotionEvent.ACTION_DOWN,
                50f,
                50f,
                0,
            )
            val up = MotionEvent.obtain(
                downTime,
                downTime + 20,
                MotionEvent.ACTION_UP,
                50f,
                50f,
                0,
            )

            try {
                view.onTouchEvent(down)
                view.onTouchEvent(up)
                assertEquals(1, haptics)
            } finally {
                down.recycle()
                up.recycle()
            }
        }
    }

    @Test
    fun releaseUsesTouchSlopWithoutCommittingFarDrift() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        var commits = 0

        instrumentation.runOnMainSync {
            val view = GlassKeyView(
                context = instrumentation.targetContext,
                key = KeyboardKey("A", KeyboardKeyAction.Insert, "a"),
                onClick = { commits += 1 },
            ).apply {
                layout(0, 0, 100, 100)
            }
            val downTime = SystemClock.uptimeMillis()
            val down = MotionEvent.obtain(
                downTime,
                downTime,
                MotionEvent.ACTION_DOWN,
                50f,
                50f,
                0,
            )
            val upOutside = MotionEvent.obtain(
                downTime,
                downTime + 20,
                MotionEvent.ACTION_UP,
                104f,
                50f,
                0,
            )
            val secondDown = MotionEvent.obtain(
                downTime + 40,
                downTime + 40,
                MotionEvent.ACTION_DOWN,
                50f,
                50f,
                0,
            )
            val upFarOutside = MotionEvent.obtain(
                downTime + 40,
                downTime + 60,
                MotionEvent.ACTION_UP,
                150f,
                50f,
                0,
            )

            try {
                view.onTouchEvent(down)
                assertEquals("touch-down must remain correctable", 0, commits)

                view.onTouchEvent(upOutside)
                assertEquals("small lift drift must commit exactly once", 1, commits)

                view.onTouchEvent(secondDown)
                view.onTouchEvent(upFarOutside)
                assertEquals("a deliberate slide away must cancel the wrong key", 1, commits)
            } finally {
                down.recycle()
                upOutside.recycle()
                secondDown.recycle()
                upFarOutside.recycle()
            }
        }
    }
}

// A held A–M key must type its letter, not its mark, when the other thumb keeps typing.
@RunWith(AndroidJUnit4::class)
class GlassKeyViewHintRolloverTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private fun hinted(letter: String, out: MutableList<String>, marks: MutableList<String>) =
        GlassKeyView(
            context = instrumentation.targetContext,
            key = KeyboardKey(letter.uppercase(), KeyboardKeyAction.Insert, letter, hint = "៘"),
            onClick = { out += letter },
        ).apply {
            onHintLongPress = { marks += it }
            layout(0, 0, 100, 100)
        }

    private fun plain(letter: String, out: MutableList<String>) =
        GlassKeyView(
            context = instrumentation.targetContext,
            key = KeyboardKey(letter.uppercase(), KeyboardKeyAction.Insert, letter),
            onClick = { out += letter },
        ).apply { layout(0, 0, 100, 100) }

    private fun send(view: GlassKeyView, action: Int, downTime: Long) {
        val event = MotionEvent.obtain(downTime, SystemClock.uptimeMillis(), action, 50f, 50f, 0)
        try { view.onTouchEvent(event) } finally { event.recycle() }
    }

    @Test
    fun heldHintedKey_typesItsLetterFirst_whenAnotherKeyGoesDown_andNeverTheMark() {
        val typed = mutableListOf<String>()
        val marks = mutableListOf<String>()
        lateinit var h: GlassKeyView
        lateinit var j: GlassKeyView
        lateinit var k: GlassKeyView
        val hDown = SystemClock.uptimeMillis()
        instrumentation.runOnMainSync {
            h = hinted("h", typed, marks); j = plain("j", typed); k = plain("k", typed)
            send(h, MotionEvent.ACTION_DOWN, hDown)
            val jDown = SystemClock.uptimeMillis()
            send(j, MotionEvent.ACTION_DOWN, jDown); send(j, MotionEvent.ACTION_UP, jDown)
            val kDown = SystemClock.uptimeMillis()
            send(k, MotionEvent.ACTION_DOWN, kDown); send(k, MotionEvent.ACTION_UP, kDown)
        }
        Thread.sleep(600) // well past the 350 ms hint hold
        instrumentation.runOnMainSync { send(h, MotionEvent.ACTION_UP, hDown) }
        instrumentation.waitForIdleSync()
        assertEquals(listOf("h", "j", "k"), typed)
        assertEquals(emptyList<String>(), marks)
    }

    @Test
    fun aLoneHeldHintedKey_stillTypesItsMark() {
        val typed = mutableListOf<String>()
        val marks = mutableListOf<String>()
        lateinit var h: GlassKeyView
        val hDown = SystemClock.uptimeMillis()
        instrumentation.runOnMainSync {
            h = hinted("h", typed, marks)
            send(h, MotionEvent.ACTION_DOWN, hDown)
        }
        Thread.sleep(600)
        instrumentation.runOnMainSync { send(h, MotionEvent.ACTION_UP, hDown) }
        instrumentation.waitForIdleSync()
        assertEquals(listOf("៘"), marks)
        assertEquals(emptyList<String>(), typed)
    }

    @Test
    fun aQuickTapOnAHintedKey_typesItsLetterOnce() {
        val typed = mutableListOf<String>()
        val marks = mutableListOf<String>()
        lateinit var h: GlassKeyView
        instrumentation.runOnMainSync {
            h = hinted("h", typed, marks)
            val t = SystemClock.uptimeMillis()
            send(h, MotionEvent.ACTION_DOWN, t); send(h, MotionEvent.ACTION_UP, t)
        }
        assertEquals(listOf("h"), typed)
        assertEquals(emptyList<String>(), marks)
    }
}
