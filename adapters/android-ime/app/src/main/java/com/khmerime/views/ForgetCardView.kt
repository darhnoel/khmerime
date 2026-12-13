package com.khmerime.views

import com.khmerime.R
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View

// ForgetCardView
// ==============
// The Forget card and its Undo notice, drawn by the last child of the keyboard root, so both
// stay inside the keyboard window. The card sits under the long-pressed word (above it when the
// keyboard has no room below); a tap on it forgets, a tap anywhere else closes it. The notice
// covers the row the word sat in, with Undo beside the message; touches outside the notice reach
// the keys. ForgetFlow decides what shows; this view draws it and reports taps.

class ForgetCardView(context: Context) : View(context) {

    var onForget: () -> Unit = {}
    var onDismiss: () -> Unit = {}
    var onUndo: () -> Unit = {}

    private enum class Mode { Hidden, Card, Notice }

    private var mode = Mode.Hidden
    private val attachment = ForgetCardAttachment<View>()
    private var cardLabel = ""
    private var message = ""
    private var undoLabel = ""
    private val cardRect = RectF()
    private val noticeRect = RectF()
    private val undoRect = RectF()
    private var pressed = false

    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.LEFT
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 16f, resources.displayMetrics)
    }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = dp(1f)
    }

    init {
        visibility = INVISIBLE
    }

    // The long-pressed word and the row it sits in, for the card and the notice that follow.
    fun attachTo(anchor: View, row: View) {
        attachment.attach(anchor, row)
    }

    fun showCard(label: String) {
        val word = rectOf(attachment.anchor ?: return)
        cardLabel = label
        val cardWidth = textPaint.measureText(label) + dp(CARD_PADDING_DP) * 2
        val cardHeight = dp(CARD_HEIGHT_DP)
        val margin = dp(EDGE_MARGIN_DP)
        val left = (word.centerX() - cardWidth / 2f).coerceAtMost(width - margin - cardWidth).coerceAtLeast(margin)
        var top = word.bottom + dp(GAP_DP)
        if (top + cardHeight > height) top = word.top - dp(GAP_DP) - cardHeight
        cardRect.set(left, top, left + cardWidth, top + cardHeight)
        show(Mode.Card)
    }

    // `message` is the forgotten notice; `undo` sits beside it after a dot.
    fun showNotice(message: String, undo: String) {
        noticeRect.set(rectOf(attachment.row ?: return))
        this.message = message
        undoLabel = undo
        val messageWidth = textPaint.measureText(message)
        val dotWidth = textPaint.measureText(DOT)
        val undoWidth = textPaint.measureText(undo)
        val start = noticeRect.centerX() - (messageWidth + dotWidth + undoWidth) / 2f
        val undoStart = start + messageWidth + dotWidth
        undoRect.set(undoStart - dp(UNDO_SLOP_DP), noticeRect.top, undoStart + undoWidth + dp(UNDO_SLOP_DP), noticeRect.bottom)
        show(Mode.Notice)
    }

    // The row stays attached: the Undo notice that follows a forget covers it.
    fun hide() {
        attachment.closeCard()
        show(Mode.Hidden)
    }

    private fun show(next: Mode) {
        mode = next
        pressed = false
        visibility = if (next == Mode.Hidden) INVISIBLE else VISIBLE
        invalidate()
    }

    // Fills the keyboard root it is laid over; reports no size of its own so the keyboard keeps
    // the height its rows give it.
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(exactOrZero(widthMeasureSpec), exactOrZero(heightMeasureSpec))
    }

    private fun exactOrZero(spec: Int): Int =
        if (MeasureSpec.getMode(spec) == MeasureSpec.EXACTLY) MeasureSpec.getSize(spec) else 0

    override fun onDraw(canvas: Canvas) {
        val dark = isKeyboardDark(context, resources.configuration)
        when (mode) {
            Mode.Hidden -> Unit
            Mode.Card -> drawCard(canvas, dark)
            Mode.Notice -> drawNotice(canvas, dark)
        }
    }

    private fun drawCard(canvas: Canvas, dark: Boolean) {
        val radius = dp(CORNER_DP)
        fillPaint.color = GlassColorSpec.keyPreviewBackground(dark)
        if (pressed) fillPaint.alpha = 200
        canvas.drawRoundRect(cardRect, radius, radius, fillPaint)
        borderPaint.color = GlassColorSpec.borderColor(dark)
        canvas.drawRoundRect(cardRect, radius, radius, borderPaint)
        textPaint.color = GlassColorSpec.keyTextColor(dark)
        canvas.drawText(cardLabel, cardRect.left + dp(CARD_PADDING_DP), baseline(cardRect), textPaint)
    }

    private fun drawNotice(canvas: Canvas, dark: Boolean) {
        // The keyboard tint made solid, so the row underneath does not show through.
        fillPaint.color = GlassColorSpec.keyboardBackground(dark) or (0xFF shl 24)
        canvas.drawRect(noticeRect, fillPaint)
        val y = baseline(noticeRect)
        val messageWidth = textPaint.measureText(message)
        val dotWidth = textPaint.measureText(DOT)
        val undoStart = undoRect.left + dp(UNDO_SLOP_DP)
        val start = undoStart - dotWidth - messageWidth
        textPaint.color = GlassColorSpec.keyTextColor(dark)
        canvas.drawText(message, start, y, textPaint)
        textPaint.color = GlassColorSpec.keyHintTextColor(dark)
        canvas.drawText(DOT, start + messageWidth, y, textPaint)
        textPaint.color = resources.getColor(R.color.brand_amber, context.theme)
        if (pressed) textPaint.alpha = 140
        canvas.drawText(undoLabel, undoStart, y, textPaint)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean = when (mode) {
        Mode.Hidden -> false
        Mode.Card -> cardTouch(event)
        Mode.Notice -> noticeTouch(event)
    }

    // Every touch belongs to the card while it shows: on it, a tap forgets; elsewhere, it closes.
    private fun cardTouch(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!cardRect.contains(event.x, event.y)) {
                    onDismiss()
                    return true
                }
                pressed = true
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                invalidate()
            }
            MotionEvent.ACTION_UP -> {
                val tapped = pressed && cardRect.contains(event.x, event.y)
                pressed = false
                invalidate()
                if (tapped) onForget()
            }
            MotionEvent.ACTION_CANCEL -> {
                pressed = false
                invalidate()
            }
        }
        return true
    }

    // The notice takes touches on its own row only; Undo answers a tap.
    private fun noticeTouch(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!noticeRect.contains(event.x, event.y)) return false
                pressed = undoRect.contains(event.x, event.y)
                if (pressed) performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                invalidate()
            }
            MotionEvent.ACTION_UP -> {
                val tapped = pressed && undoRect.contains(event.x, event.y)
                pressed = false
                invalidate()
                if (tapped) onUndo()
            }
            MotionEvent.ACTION_CANCEL -> {
                pressed = false
                invalidate()
            }
        }
        return true
    }

    // `view`'s bounds in this view's coordinates.
    private fun rectOf(view: View): RectF {
        val target = IntArray(2)
        val self = IntArray(2)
        view.getLocationInWindow(target)
        getLocationInWindow(self)
        val left = (target[0] - self[0]).toFloat()
        val top = (target[1] - self[1]).toFloat()
        return RectF(left, top, left + view.width, top + view.height)
    }

    private fun baseline(rect: RectF): Float = rect.centerY() - (textPaint.descent() + textPaint.ascent()) / 2f

    private fun dp(value: Float): Float =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value, resources.displayMetrics)

    private companion object {
        const val DOT = " · "
        const val CARD_HEIGHT_DP = 44f
        const val CARD_PADDING_DP = 18f
        const val CORNER_DP = 10f
        const val GAP_DP = 4f
        const val EDGE_MARGIN_DP = 8f
        const val UNDO_SLOP_DP = 12f
    }
}
