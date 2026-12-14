package com.khmerime.views

import android.annotation.SuppressLint
import android.view.MotionEvent
import android.view.View

// Hands the right part of a key's touch area to a neighbouring key. A gesture that goes
// down at or beyond `startX` (in the host key's coordinates) belongs to `target` for its
// whole sequence (down, move, up, cancel), so the target's press look, hint long-press and
// rollover behave as on the target itself. Screen (raw) coordinates are untouched, so the
// target's own press/release check still cancels a press that drags far away. A gesture
// that goes down left of `startX` stays with the host key.
@SuppressLint("ClickableViewAccessibility")
class TouchRegionForwarder(
    private val target: () -> View?,
    private val startX: () -> Float,
) : View.OnTouchListener {

    private var forwarding = false

    override fun onTouch(host: View, event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            forwarding = event.x >= startX() && target() != null
        }
        if (!forwarding) return false
        val key = target() ?: return false
        val (x, y) = TouchForwarding.clampInto(
            event.x + host.left - key.left,
            event.y + host.top - key.top,
            width = key.width,
            height = key.height,
        )
        val forwarded = MotionEvent.obtain(event)
        forwarded.setLocation(x, y)
        key.dispatchTouchEvent(forwarded)
        forwarded.recycle()
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            forwarding = false
        }
        return true
    }
}
