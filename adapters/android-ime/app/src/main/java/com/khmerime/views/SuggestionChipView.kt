package com.khmerime.views

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.widget.LinearLayout

class SuggestionChipView(context: Context) : View(context) {

    private var text: String = ""
    private var style: SuggestionStyle = SuggestionStyle.Plain
    private var marker: SuggestionMarker? = null
    private var onClick: () -> Unit = {}
    private var onLongPress: (() -> Unit)? = null
    // True once the held press fired onLongPress, so the lift that follows is no tap.
    private var longPressed = false
    private val firePress = Runnable {
        longPressed = true
        pressAnimator.release()
        performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        onLongPress?.invoke()
    }
    private var squish = 0f
    private val pressAnimator = GlassKeyPressAnimator(onUpdate = { amount ->
        squish = amount
        invalidate()
    })

    // Re-styles a pooled chip for its new candidate/selection state instead of allocating a new
    // view. A saved personal word shows ★ in the accent color. ADR-0016: a model phrase
    // (`fromModel`) shows a ✦; it's drawn RED only when the phrase is NOT lexicon-verified
    // (out-of-Lexicon = unverified trust warning), else the normal color. See SuggestionMarker.
    // `onLongPress` answers a held press (the Forget card on a ★ chip); null leaves the chip tap-only.
    fun update(
        text: String,
        style: SuggestionStyle,
        fromModel: Boolean = false,
        lexiconVerified: Boolean = true,
        personal: Boolean = false,
        onLongPress: (() -> Unit)? = null,
        onClick: () -> Unit,
    ) {
        this.text = text
        this.style = style
        textPaint.textSize = sp(style.textSizeSp)
        markerPaint.textSize = sp(style.textSizeSp)
        textPaint.typeface = if (style.bold) Typeface.create("sans-serif-medium", Typeface.NORMAL) else Typeface.DEFAULT
        this.marker = SuggestionMarker.forChip(personal, fromModel, lexiconVerified)
        this.onClick = onClick
        this.onLongPress = onLongPress
        removeCallbacks(firePress)
        // New text may be wider/narrower — re-measure so the box fits the whole phrase.
        requestLayout()
        invalidate()
    }

    // Size the box to its text (+ breathing room), with a minimum so short word
    // candidates stay uniformly tappable. A whole-phrase card therefore extends to
    // cover the full phrase instead of clipping at a fixed width.
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val markerWidth = marker?.let { markerPaint.measureText(it.glyph) } ?: 0f
        val contentWidth = markerWidth + textPaint.measureText(text) + horizontalPadding * 2
        val width = maxOf(minWidth.toFloat(), contentWidth).toInt()
        setMeasuredDimension(
            resolveSize(width, widthMeasureSpec),
            MeasureSpec.getSize(heightMeasureSpec),
        )
    }

    // Half of the iOS gap between suggestions (13pt words, 16pt phrases), so
    // neighbouring words sit that far apart with no chip drawn between them.
    private val horizontalPadding: Float
        get() = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            if (style == SuggestionStyle.Phrase) 8f else 6.5f,
            resources.displayMetrics,
        )
    private val tappableMinWidth: Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 44f, resources.displayMetrics).toInt()

    // A chip that takes an equal share of its row (the idle digits) drops the 44 dp floor: ten of
    // them would need 440 dp, wider than a phone, and the row's share is the width that counts.
    private val minWidth: Int get() = if (equalShare) 0 else tappableMinWidth

    var equalShare: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            requestLayout()
        }

    private val isDark: Boolean
        get() = (resources.configuration.uiMode and
                android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
                android.content.res.Configuration.UI_MODE_NIGHT_YES

    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_SP, 18f,
            context.resources.displayMetrics,
        )
    }
    // The ★ / ✦ marker, drawn left-aligned before the label.
    private val markerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.LEFT
        textSize = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_SP, 18f,
            context.resources.displayMetrics,
        )
    }

    private fun sp(value: Float): Float =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, value, resources.displayMetrics)

    override fun onDraw(canvas: Canvas) {
        val save = canvas.save()
        val scale = 1f - squish * 0.08f
        canvas.scale(scale, scale, width / 2f, height / 2f)
        // Plain text on the keyboard glass, as on iOS: no chip, no rim.
        textPaint.color = style.textColor(isDark)

        val baseline = height / 2f - (textPaint.descent() + textPaint.ascent()) / 2f
        val marker = marker
        if (marker != null) {
            // Center the [marker + label] pair: marker left-aligned, label centered in the
            // remaining width.
            markerPaint.color = marker.color ?: textPaint.color
            val markerWidth = markerPaint.measureText(marker.glyph)
            val labelWidth = textPaint.measureText(text)
            val start = (width - markerWidth - labelWidth) / 2f
            canvas.drawText(marker.glyph, start, baseline, markerPaint)
            canvas.drawText(text, start + markerWidth + labelWidth / 2f, baseline, textPaint)
        } else {
            canvas.drawText(text, width / 2f, baseline, textPaint)
        }
        canvas.restoreToCount(save)
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(firePress)
        super.onDetachedFromWindow()
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!isEnabled) return false
        when (event.actionMasked) {
            MotionEvent.ACTION_UP -> {
                removeCallbacks(firePress)
                pressAnimator.release()
                if (!longPressed && event.x in 0f..width.toFloat() && event.y in 0f..height.toFloat()) onClick()
                return true
            }
            MotionEvent.ACTION_DOWN -> {
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                pressAnimator.press()
                longPressed = false
                if (onLongPress != null) postDelayed(firePress, ViewConfiguration.getLongPressTimeout().toLong())
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                // A finger that slides off the chip holds no long-press.
                if (event.x !in 0f..width.toFloat() || event.y !in 0f..height.toFloat()) removeCallbacks(firePress)
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                removeCallbacks(firePress)
                pressAnimator.release()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    companion object {
        // The chip's place in the candidate row: as wide as its text, or (equalShare) a weighted
        // share of the row. The row is a fill-viewport scroller, so shares add up to its exact width.
        fun rowParams(equalShare: Boolean, verticalMarginPx: Int): LinearLayout.LayoutParams =
            LinearLayout.LayoutParams(
                if (equalShare) 0 else LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.MATCH_PARENT,
                if (equalShare) 1f else 0f,
            ).apply {
                topMargin = verticalMarginPx
                bottomMargin = verticalMarginPx
            }
    }
}
