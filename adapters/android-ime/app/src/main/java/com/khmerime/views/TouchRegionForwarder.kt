package com.khmerime.views

import android.annotation.SuppressLint
import android.view.MotionEvent
import android.view.View

// Hands a key's touches to another key. `resolve` gets the host key and the point where a
// gesture goes down (host coordinates) and answers the key that owns the whole gesture, or
// null to keep it on the host. The owner receives the full sequence (down, move, up, cancel),
// so its press look, hint long-press and rollover behave as on the key itself. Screen (raw)
// coordinates are untouched, so the owner's own press/release check still cancels a press
// that drags far away.
@SuppressLint("ClickableViewAccessibility")
class TouchRegionForwarder(
    private val resolve: (host: View, x: Float, y: Float) -> View?,
) : View.OnTouchListener {

    private var owner: View? = null

    override fun onTouch(host: View, event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            owner = resolve(host, event.x, event.y)
        }
        val key = owner ?: return false
        val (hostLeft, hostTop) = TouchForwarding.offsetInRoot(host)
        val (keyLeft, keyTop) = TouchForwarding.offsetInRoot(key)
        val (x, y) = TouchForwarding.clampInto(
            event.x + hostLeft - keyLeft,
            event.y + hostTop - keyTop,
            width = key.width,
            height = key.height,
        )
        val forwarded = MotionEvent.obtain(event)
        forwarded.setLocation(x, y)
        key.dispatchTouchEvent(forwarded)
        forwarded.recycle()
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
            owner = null
        }
        return true
    }
}
