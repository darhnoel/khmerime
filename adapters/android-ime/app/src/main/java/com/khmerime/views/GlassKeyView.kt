package com.khmerime.views

import com.khmerime.layout.HintFit
import com.khmerime.layout.KeyboardKey
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.drawable.Drawable
import android.os.Bundle
import android.util.TypedValue
import androidx.core.content.ContextCompat
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityNodeInfo
import com.khmerime.R

open class GlassKeyView(
    context: Context,
    private var key: KeyboardKey,
    private var isActive: Boolean = false,
    private val onClick: () -> Unit,
) : View(context) {

    private val isDark: Boolean
        get() = (resources.configuration.uiMode and
                android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
                android.content.res.Configuration.UI_MODE_NIGHT_YES

    // Lazily-loaded, mutable drawable for icon keys (e.g. the globe). Tinted to
    // the current text color each draw so it tracks light/dark + active state.
    private var iconDrawable: Drawable? = null

    // The resting look: dimmed, while the key's area routes its touches elsewhere.
    var resting = false
        set(value) {
            if (field != value) { field = value; invalidate() }
        }

    private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }

    private val hintPaint = Paint(Paint.ANTI_ALIAS_FLAG)

    private val rect = RectF()
    private val hintBounds = Rect()
    private val visualInset = (2 * resources.displayMetrics.density).toInt()
    private val cornerRadius get() = GlassColorSpec.keyCornerRadius((height - visualInset * 2).coerceAtLeast(0).toFloat())

    private val squishScale get() = 1f - squish * 0.08f

    private var squish = 0f

    // Held down: draws the iOS pressed fill until release or cancel.
    protected var isHeld = false
        set(value) {
            if (field != value) { field = value; invalidate() }
        }

    // Drives the press "squish" as a draw-time effect, not a view transform.
    // Scaling the View via scaleX/scaleY shrinks its touch geometry too:
    // Android hit-tests a child through its inverse matrix, so a key held
    // mid-squish (90 ms release) grows a ~4% dead ring on every edge, and
    // off-beat rapid taps land in it and are silently dropped. Painting the
    // squish in onDraw keeps the hit rect full-size.
    protected fun applySquish(amount: Float) {
        squish = amount
        invalidate()
    }

    protected open fun performKeyPressHaptic() {
        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    private val animator = GlassKeyPressAnimator(onUpdate = { applySquish(it) })
    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop.toFloat()
    private var pressedBounds: PressedKeyBounds? = null

    // Keypress preview bubble. Set by the service for character-producing keys.
    var onPreviewShow: ((GlassKeyView) -> Unit)? = null
    var onPreviewHide: (() -> Unit)? = null

    // Optional long-press (e.g. the globe → system keyboard picker). When it
    // fires, the following ACTION_UP does NOT also invoke the tap.
    var onLongPress: (() -> Unit)? = null

    // Long-press on a key that carries a hint hands the hint to this callback
    // (the Khmer top row inserts its digit) and shows it in the key preview.
    var onHintLongPress: ((String) -> Unit)? = null
    private val longPressHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var longPressFired = false

    // What a hint long-press inserts: the bare mark when the hint is drawn on a dotted circle.
    private val hintInsert: String? get() = key.hintInput ?: key.hint
    // True once another key's touch-down sent this held key's letter, so its release sends nothing.
    private var tapSentEarly = false
    private val longPressRunnable = Runnable {
        pendingHints.release(this)
        longPressFired = true
        val hint = hintInsert
        if (hint != null && onHintLongPress != null) {
            onPreviewShow?.invoke(this)
            onHintLongPress?.invoke(hint)
        } else {
            onLongPress?.invoke()
        }
    }

    // Optional horizontal slide (the space bar moving the cursor). Each step is
    // -1 or +1; it returns whether the cursor moved, which earns a haptic tick.
    // Once the finger travels past the dead zone the touch is a slide, shows
    // SLIDE_LABEL, and its release never taps.
    var onSlideStep: ((Int) -> Boolean)? = null
    private val density = resources.displayMetrics.density
    private val slideTracker = SpaceSlideTracker(
        deadZone = SLIDE_DEAD_ZONE_DP * density,
        step = SLIDE_STEP_DP * density,
    )
    private var keyBeforeSlide: KeyboardKey? = null

    private fun slideTo(x: Float) {
        val wasSliding = slideTracker.isSliding
        val steps = slideTracker.move(x)
        if (!wasSliding && slideTracker.isSliding) {
            keyBeforeSlide = key
            relabel(key.copy(label = SLIDE_LABEL), isActive)
        }
        val direction = if (steps < 0) -1 else 1
        repeat(kotlin.math.abs(steps)) {
            if (onSlideStep?.invoke(direction) == true) {
                performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            }
        }
    }

    // Ends the touch's slide; returns whether it was one.
    private fun endSlide(): Boolean {
        val wasSliding = slideTracker.isSliding
        slideTracker.up()
        keyBeforeSlide?.let { relabel(it, isActive) }
        keyBeforeSlide = null
        return wasSliding
    }

    // TalkBack cannot long-press at the hint's 350 ms, so a key with a hint label
    // offers the same insert as a custom accessibility action.
    override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(info)
        val label = key.hintLabel
        if (label != null && onHintLongPress != null) {
            info.addAction(AccessibilityNodeInfo.AccessibilityAction(R.id.key_hint_action, label))
        }
    }

    override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
        val hint = hintInsert
        val callback = onHintLongPress
        if (action == R.id.key_hint_action && hint != null && callback != null) {
            callback(hint)
            return true
        }
        return super.performAccessibilityAction(action, arguments)
    }

    // While a hint long-press is active the preview shows the hint, else the label.
    val previewLabel: String get() = if (longPressFired) key.hint ?: key.label else key.label

    // Redraw with a new keycap in place (English Shift flips letter case and the
    // ⇧/⇪ glyph). The view stays attached, so a finger already down on another
    // key during fast typing keeps its touch.
    fun relabel(newKey: KeyboardKey, active: Boolean) {
        if (newKey == key && active == isActive) return
        if (newKey.iconRes != key.iconRes) iconDrawable = null
        key = newKey
        isActive = active
        invalidate()
    }

    fun copyVisualBounds(out: Rect) {
        out.set(
            visualInset,
            visualInset,
            (width - visualInset).coerceAtLeast(visualInset),
            (height - visualInset).coerceAtLeast(visualInset),
        )
    }

    protected fun capturePressedBounds(event: MotionEvent) {
        pressedBounds = PressedKeyBounds.fromDown(
            rawX = event.rawX,
            rawY = event.rawY,
            localX = event.x,
            localY = event.y,
            width = width,
            height = height,
        )
    }

    protected fun releaseIsInsidePressedBounds(event: MotionEvent, slop: Float = touchSlop): Boolean =
        pressedBounds?.contains(event.rawX, event.rawY, slop) == true

    protected fun clearPressedBounds() {
        pressedBounds = null
    }

    override fun onDraw(canvas: Canvas) {
        val dark = isDark
        // Pressed wins while held, as on iOS (KeyStyle.updateGlassAppearance).
        bgPaint.color = when {
            isHeld -> GlassColorSpec.pressedBackground(dark)
            isActive -> GlassColorSpec.toggleActiveBackground(dark)
            else -> GlassColorSpec.backgroundColor(dark)
        }
        borderPaint.color = GlassColorSpec.borderColor(dark)
        textPaint.color = if (isActive) GlassColorSpec.toggleActiveTextColor()
                          else GlassColorSpec.keyTextColor(dark)
        if (resting) textPaint.alpha = (textPaint.alpha * RESTING_ALPHA).toInt()
        val spSize = GlassColorSpec.keyLabelSizeSp(key.label)
        textPaint.textSize = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_SP, spSize, resources.displayMetrics,
        )

        val save = canvas.save()
        canvas.scale(squishScale, squishScale, width / 2f, height / 2f)
        rect.set(
            visualInset.toFloat(),
            visualInset.toFloat(),
            (width - visualInset).toFloat(),
            (height - visualInset).toFloat(),
        )
        canvas.drawRoundRect(rect, cornerRadius, cornerRadius, bgPaint)
        canvas.drawRoundRect(rect, cornerRadius, cornerRadius, borderPaint)
        val iconRes = key.iconRes
        if (iconRes != null) {
            drawIcon(canvas, iconRes, tint = textPaint.color)
        } else {
            canvas.drawText(key.label, width / 2f, height / 2f - (textPaint.descent() + textPaint.ascent()) / 2f, textPaint)
        }
        key.hint?.let { drawHint(canvas, it, dark) }
        canvas.restoreToCount(save)
    }

    // Small muted glyph in the key's top-right corner. It keeps the standard hint
    // size when it fits the hint box and shrinks until it does, so it never crosses
    // the key's edge.
    private fun drawHint(canvas: Canvas, hint: String, dark: Boolean) {
        hintPaint.color = GlassColorSpec.keyHintTextColor(dark)
        val baseSize = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_SP, GlassColorSpec.keyHintSizeSp(), resources.displayMetrics,
        )
        hintPaint.textSize = baseSize
        hintPaint.getTextBounds(hint, 0, hint.length, hintBounds)
        val margin = HINT_MARGIN_DP * density
        val (boxWidth, boxHeight) = HintFit.box(
            keyWidth = width - visualInset * 2 - margin * 2,
            keyHeight = height - visualInset * 2 - margin * 2,
        )
        val scale = HintFit.scale(hintBounds.width().toFloat(), hintBounds.height().toFloat(), boxWidth, boxHeight)
        hintPaint.textSize = baseSize * scale
        // Place by the measured ink, not the font ascent, so a mark that rises above
        // the ascent line still sits inside the key.
        val (x, y) = HintFit.origin(
            inkTop = hintBounds.top.toFloat(),
            inkRight = hintBounds.right.toFloat(),
            boxRight = width - visualInset - margin,
            boxTop = visualInset + margin,
            scale = scale,
        )
        canvas.drawText(hint, x, y, hintPaint)
    }

    // Draw an icon key: the drawable centered at ~50% of the key height, tinted
    // to `tint` so it matches the text glyphs' color in every theme/state.
    private fun drawIcon(canvas: Canvas, iconRes: Int, tint: Int) {
        val drawable = (iconDrawable ?: ContextCompat.getDrawable(context, iconRes)?.also {
            iconDrawable = it
        }) ?: return
        drawable.mutate().setColorFilter(tint, PorterDuff.Mode.SRC_IN)
        val size = (minOf(width, height) * 0.5f).toInt()
        val left = (width - size) / 2
        val top = (height - size) / 2
        drawable.setBounds(left, top, left + size, top + size)
        drawable.draw(canvas)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                supersedePendingHint()
                capturePressedBounds(event)
                slideTracker.down(event.x)
                performKeyPressHaptic()
                isHeld = true
                animator.press()
                longPressFired = false
                tapSentEarly = false
                onPreviewShow?.invoke(this)
                val hinted = key.hint != null && onHintLongPress != null
                if (hinted) {
                    pendingHints.hold(this) {
                        longPressHandler.removeCallbacks(longPressRunnable)
                        tapSentEarly = true
                        onClick()
                    }
                }
                if (hinted || onLongPress != null) {
                    longPressHandler.postDelayed(
                        longPressRunnable,
                        if (hinted) HINT_LONG_PRESS_MS else LONG_PRESS_MS,
                    )
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                longPressHandler.removeCallbacks(longPressRunnable)
                pendingHints.release(this)
                isHeld = false
                animator.release()
                onPreviewHide?.invoke()
                val accepted = releaseIsInsidePressedBounds(event)
                clearPressedBounds()
                val slid = endSlide()
                // A fired long-press or a slide consumes the gesture — no tap on release.
                if (accepted && !longPressFired && !slid && !tapSentEarly) {
                    onClick()
                }
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                if (onSlideStep != null) {
                    slideTo(event.x)
                    return true
                }
            }
            MotionEvent.ACTION_CANCEL -> {
                longPressHandler.removeCallbacks(longPressRunnable)
                pendingHints.release(this)
                clearPressedBounds()
                endSlide()
                isHeld = false
                animator.release()
                onPreviewHide?.invoke()
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    // A key that goes down sends the pending hinted key's letter first, so fast typing across
    // A–M keeps the letters in the order they were pressed (iOS does the same).
    protected fun supersedePendingHint() = pendingHints.supersede()

    private companion object {
        val pendingHints = PendingHintHold()
        const val LONG_PRESS_MS = 500L // match iOS GlobeKeyButton.longPressDuration
        const val HINT_LONG_PRESS_MS = 350L // a hinted letter key inserts its hint sooner than the globe's picker
        const val RESTING_ALPHA = 0.35f
        const val HINT_MARGIN_DP = 4f
        const val SLIDE_DEAD_ZONE_DP = 12f
        const val SLIDE_STEP_DP = 10f
        const val SLIDE_LABEL = "◀ ▶"
    }
}
