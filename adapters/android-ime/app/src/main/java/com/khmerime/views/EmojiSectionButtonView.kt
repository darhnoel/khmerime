package com.khmerime.views

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.khmerime.emoji.EmojiSectionKind

// EmojiSectionButtonView
// ======================
// One section button in the emoji panel's bottom row. The current section sits on a round grey
// backdrop; the others are dimmed to half.
class EmojiSectionButtonView(context: Context, val kind: EmojiSectionKind) : View(context) {

    private val isDark: Boolean = isKeyboardDark(context, resources.configuration)

    var current = false
        set(value) {
            if (field != value) { field = value; invalidate() }
        }

    var onTap: (() -> Unit)? = null

    private val backdropPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = GlassColorSpec.pressedBackground(isDark)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 18f, resources.displayMetrics)
    }

    init {
        contentDescription = kind.label
        isClickable = true
    }

    override fun onDraw(canvas: Canvas) {
        val cx = width / 2f
        val cy = height / 2f
        if (current) canvas.drawCircle(cx, cy, minOf(width, height) * 0.42f, backdropPaint)
        textPaint.alpha = if (current) 255 else 128
        val baseline = cy - (textPaint.descent() + textPaint.ascent()) / 2f
        canvas.drawText(kind.icon, cx, baseline, textPaint)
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
