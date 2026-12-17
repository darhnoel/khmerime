package com.khmerime.views

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.util.AttributeSet
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.khmerime.R

// ChevronBackView
// ===============
// ‹ beside the emoji search field: back to the emoji panel.
class ChevronBackView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : View(context, attrs) {

    private val density = resources.displayMetrics.density
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 2.5f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        color = GlassColorSpec.keyTextColor(isKeyboardDark(context, resources.configuration))
    }
    private val path = Path()

    var onTap: (() -> Unit)? = null

    init {
        contentDescription = context.getString(R.string.emoji_back)
        isClickable = true
    }

    override fun onDraw(canvas: Canvas) {
        val half = 9f * density
        val cx = width / 2f + half * 0.25f
        val cy = height / 2f
        path.reset()
        path.moveTo(cx + half * 0.5f, cy - half)
        path.lineTo(cx - half * 0.5f, cy)
        path.lineTo(cx + half * 0.5f, cy + half)
        canvas.drawPath(path, paint)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            MotionEvent.ACTION_UP ->
                if (event.x in 0f..width.toFloat() && event.y in 0f..height.toFloat()) performClick()
        }
        return true
    }

    override fun performClick(): Boolean {
        super.performClick()
        onTap?.invoke()
        return true
    }
}
