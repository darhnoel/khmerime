package com.khmerime.dashboard

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView

// ScrollThumbView
// ===============
// The thin thumb beside a long saved-words list. It sits over the list's right edge, follows the
// scroll, and dragging it jumps through the list. Only a touch on the thumb itself is taken; the
// rest of the strip passes touches to the rows below. Geometry is ScrollThumbMath.
class ScrollThumbView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : View(context, attrs) {

    private var list: RecyclerView? = null
    private val density = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val thumb = RectF()
    private var dragging = false
    private var grab = 0f

    fun attach(list: RecyclerView) {
        this.list = list
        list.addOnScrollListener(object : RecyclerView.OnScrollListener() {
            override fun onScrolled(recyclerView: RecyclerView, dx: Int, dy: Int) = invalidate()
        })
        list.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> invalidate() }
    }

    private val track: Float get() = (height - paddingTop - paddingBottom).toFloat()

    // Updates `thumb`; false when the list does not scroll.
    private fun measureThumb(): Boolean {
        val l = list ?: return false
        val range = l.computeVerticalScrollRange()
        val extent = l.computeVerticalScrollExtent()
        if (range <= extent || track <= 0f) return false
        val h = ScrollThumbMath.height(track, extent, range, MIN_DP * density)
        val top = paddingTop + ScrollThumbMath.top(track, h, l.computeVerticalScrollOffset(), extent, range)
        val w = (if (dragging) WIDE_DP else THIN_DP) * density
        val right = width - RIGHT_DP * density
        thumb.set(right - w, top, right, top + h)
        return true
    }

    override fun onDraw(canvas: Canvas) {
        if (!measureThumb()) return
        paint.color = if (dragging) 0xCCF4ECE2.toInt() else 0x66F4ECE2
        canvas.drawRoundRect(thumb, thumb.width() / 2f, thumb.width() / 2f, paint)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!measureThumb()) return false
                val slop = SLOP_DP * density
                if (event.y < thumb.top - slop || event.y > thumb.bottom + slop) return false
                dragging = true
                grab = (event.y - thumb.top).coerceIn(0f, thumb.height())
                parent?.requestDisallowInterceptTouchEvent(true)
                invalidate()
                return true
            }
            MotionEvent.ACTION_MOVE -> if (dragging) {
                jumpTo(event.y)
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> if (dragging) {
                dragging = false
                invalidate()
                return true
            }
        }
        return false
    }

    private fun jumpTo(y: Float) {
        val l = list ?: return
        val count = l.adapter?.itemCount ?: return
        val free = track - thumb.height()
        if (free <= 0f) return
        val fraction = (y - grab - paddingTop) / free
        (l.layoutManager as? LinearLayoutManager)
            ?.scrollToPositionWithOffset(ScrollThumbMath.positionAt(fraction, count), 0)
        invalidate()
    }

    private companion object {
        const val THIN_DP = 3f
        const val WIDE_DP = 5f
        const val RIGHT_DP = 6f
        const val MIN_DP = 32f
        const val SLOP_DP = 12f
    }
}
