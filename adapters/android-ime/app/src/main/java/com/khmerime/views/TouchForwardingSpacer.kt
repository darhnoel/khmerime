package com.khmerime.views

import android.annotation.SuppressLint
import android.content.Context
import android.view.MotionEvent
import android.view.View

// The blank margins beside the A–L row: a tap there types the neighbouring key
// instead of doing nothing (iOS parity: every point of the key area belongs to
// its nearest key). The touch is handed to the key at the nearest point on its
// edge; screen (raw) coordinates are untouched, so the key's own press/release
// check still cancels a press that drags far away.
@SuppressLint("ViewConstructor", "ClickableViewAccessibility")
class TouchForwardingSpacer(
    context: Context,
    private val target: () -> View?,
) : View(context) {

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val key = target() ?: return false
        val (x, y) = TouchForwarding.clampInto(
            event.x + left - key.left,
            event.y + top - key.top,
            width = key.width,
            height = key.height,
        )
        val forwarded = MotionEvent.obtain(event)
        forwarded.setLocation(x, y)
        val handled = key.dispatchTouchEvent(forwarded)
        forwarded.recycle()
        return handled
    }
}

object TouchForwarding {
    /** The view's top-left corner in its root's coordinates (parents' offsets summed). */
    fun offsetInRoot(view: View): Pair<Float, Float> {
        var x = 0f
        var y = 0f
        var current: View? = view
        while (current != null) {
            x += current.left
            y += current.top
            current = current.parent as? View
        }
        return x to y
    }

    /** The point inside a `width` × `height` key nearest to (x, y), in the key's coordinates. */
    fun clampInto(x: Float, y: Float, width: Int, height: Int): Pair<Float, Float> =
        x.coerceIn(0f, (width - 1).coerceAtLeast(0).toFloat()) to
            y.coerceIn(0f, (height - 1).coerceAtLeast(0).toFloat())
}
