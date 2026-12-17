package com.khmerime.views

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.util.AttributeSet
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.khmerime.R

// EmojiSearchFieldView
// ====================
// The emoji search field: a rounded field with a magnifier. In the panel (row 2) it is empty and
// a tap opens search; in search (row 1) it holds the query with a caret, and while a word is typed
// its roman after the Khmer, small and grey. When the query is wider than the field the caret
// stays in view.
class EmojiSearchFieldView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : View(context, attrs) {

    private val isDark: Boolean = isKeyboardDark(context, resources.configuration)
    private val density = resources.displayMetrics.density

    private var text = ""
    // The caret as an index into `text`, or null for no caret.
    private var caret: Int? = null
    // The roman of the word being typed, drawn after the text; null for none.
    private var roman: String? = null

    var onTap: (() -> Unit)? = null

    private val fieldPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = if (isDark) 0xFF4A4A4E.toInt() else 0xFFFFFFFF.toInt()
    }
    private val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 2f * density
        strokeCap = Paint.Cap.ROUND
        color = GlassColorSpec.keyHintTextColor(isDark)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = GlassColorSpec.keyTextColor(isDark)
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 20f, resources.displayMetrics)
    }
    private val romanPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = GlassColorSpec.keyHintTextColor(isDark)
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 14f, resources.displayMetrics)
    }
    private val caretPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        // The system tint blue of the mockup's text caret.
        color = CARET_BLUE
        strokeWidth = 2f * density
    }
    private val field = RectF()

    init {
        contentDescription = context.getString(R.string.emoji_search)
        isClickable = true
    }

    fun show(text: String, caret: Int?, roman: String? = null) {
        val clamped = caret?.coerceIn(0, text.length)
        if (text == this.text && clamped == this.caret && roman == this.roman) return
        this.text = text
        this.caret = clamped
        this.roman = roman
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val inset = 4f * density
        field.set(paddingLeft + inset, inset, width - paddingRight - inset, height - inset)
        val radius = field.height() / 2f
        canvas.drawRoundRect(field, radius, radius, fieldPaint)

        // Magnifier: a ring and its handle.
        val ring = field.height() * 0.17f
        val cx = field.left + radius * 0.9f
        val cy = field.centerY() - ring * 0.25f
        canvas.drawCircle(cx, cy, ring, iconPaint)
        val handle = ring * 0.75f
        val start = ring * 0.72f
        canvas.drawLine(cx + start, cy + start, cx + start + handle, cy + start + handle, iconPaint)

        val textLeft = cx + ring + 10f * density
        val textRight = field.right - radius * 0.6f
        val caretIndex = caret
        val upToCaret = textPaint.measureText(text, 0, caretIndex ?: text.length)
        val textWidth = textPaint.measureText(text)
        val romanText = roman?.let { " $it" }
        val contentWidth = textWidth + (romanText?.let { romanPaint.measureText(it) } ?: 0f)
        // Show the end (the roman too) when it fits, but never scroll the caret out of view.
        val shift = (contentWidth - (textRight - textLeft)).coerceIn(0f, upToCaret.coerceAtLeast(0f))
        val baseline = field.centerY() - (textPaint.descent() + textPaint.ascent()) / 2f
        val save = canvas.save()
        canvas.clipRect(textLeft, field.top, textRight, field.bottom)
        canvas.drawText(text, textLeft - shift, baseline, textPaint)
        if (romanText != null) canvas.drawText(romanText, textLeft - shift + textWidth, baseline, romanPaint)
        if (caretIndex != null) {
            val x = textLeft - shift + upToCaret + 1f * density
            val half = textPaint.textSize * 0.6f
            canvas.drawLine(x, field.centerY() - half, x, field.centerY() + half, caretPaint)
        }
        canvas.restoreToCount(save)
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

    private companion object {
        const val CARET_BLUE = 0xFF007AFF.toInt()
    }
}
