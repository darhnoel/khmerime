package com.khmerime.views

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.util.AttributeSet
import android.util.TypedValue
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import com.khmerime.R
import com.khmerime.input.SpellSnapshot

// SpellStripView
// ==============
// The preedit strip while spelling a personal word: ✕ on the left, the roman on top, the Khmer
// spelling with its cursor below, រក្សាទុក (Save) on the right. Tapping or dragging along the
// Khmer moves the cursor; tapping inside a syllable selects it (blue box) so one of its parts can
// be replaced. Everything is drawn here, inside the keyboard's own area.
class SpellStripView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : View(context, attrs) {

    var onCancel: (() -> Unit)? = null
    var onSave: (() -> Unit)? = null
    var onSetCursor: ((Int) -> Unit)? = null
    var onSelectSyllable: ((Int) -> Unit)? = null

    private var roman = ""
    private var notice: String? = null
    private var snapshot = SpellSnapshot()

    private val saveLabel = context.getString(R.string.spell_save)
    private val density = resources.displayMetrics.density
    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop.toFloat()

    private val romanPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = sp(12f)
    }
    private val khmerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = sp(24f) }
    private val savePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = sp(15f)
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
    }

    private val closeRect = RectF()
    private val saveRect = RectF()
    private val box = RectF()

    // Left edge of the Khmer line and its top/bottom, set in onDraw for hit tests.
    private var khmerLeft = 0f
    private var khmerTop = 0f
    private var khmerBottom = 0f

    private var downX = 0f
    private var dragging = false
    private var downTarget = Target.None

    private enum class Target { None, Close, Save, Word }

    // `notice`, when set, takes the roman's line (a failed Save), in the ★ accent colour.
    fun render(roman: String, snapshot: SpellSnapshot, notice: String? = null) {
        this.roman = roman
        this.notice = notice
        this.snapshot = snapshot
        contentDescription = snapshot.text
        invalidate()
    }

    private val isDark: Boolean get() = isKeyboardDark(context, resources.configuration)

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        val side = dp(48f)
        closeRect.set(0f, 0f, side, h.toFloat())
        val pillWidth = savePaint.measureText(saveLabel) + dp(28f)
        val pillHeight = dp(34f)
        val right = w - dp(8f)
        saveRect.set(right - pillWidth, (h - pillHeight) / 2f, right, (h + pillHeight) / 2f)
    }

    override fun onDraw(canvas: Canvas) {
        val dark = isDark
        val primary = if (dark) 0xFFFFFFFF.toInt() else 0xFF111111.toInt()
        val secondary = if (dark) 0xFFAAAAAA.toInt() else 0xFF666666.toInt()

        // ✕ icon.
        strokePaint.color = primary
        strokePaint.strokeWidth = dp(2f)
        val cx = closeRect.centerX()
        val cy = closeRect.centerY()
        val arm = dp(7f)
        canvas.drawLine(cx - arm, cy - arm, cx + arm, cy + arm, strokePaint)
        canvas.drawLine(cx - arm, cy + arm, cx + arm, cy - arm, strokePaint)

        // Save pill: light on dark, dark on light; faded while there is nothing to save.
        val alpha = if (snapshot.canSave) 255 else 90
        fillPaint.color = if (dark) 0xFFFFFFFF.toInt() else 0xFF1C1C1E.toInt()
        fillPaint.alpha = alpha
        canvas.drawRoundRect(saveRect, saveRect.height() / 2f, saveRect.height() / 2f, fillPaint)
        savePaint.color = if (dark) 0xFF111111.toInt() else 0xFFFFFFFF.toInt()
        savePaint.alpha = alpha
        canvas.drawText(
            saveLabel,
            saveRect.centerX(),
            saveRect.centerY() - (savePaint.descent() + savePaint.ascent()) / 2f,
            savePaint,
        )

        // Roman on top, or the notice in its place.
        val line = notice
        romanPaint.color = if (line != null) SuggestionMarker.PERSONAL_COLOR else secondary
        val centerX = (closeRect.right + saveRect.left) / 2f
        val romanBaseline = dp(4f) - romanPaint.ascent()
        canvas.drawText(line ?: roman, centerX, romanBaseline, romanPaint)

        // Khmer with the cursor and the selected syllable's box.
        val text = snapshot.text
        khmerPaint.color = primary
        val textWidth = advance(text.length)
        khmerLeft = centerX - textWidth / 2f
        khmerTop = romanBaseline + romanPaint.descent() + dp(2f)
        val khmerBaseline = khmerTop - khmerPaint.ascent()
        khmerBottom = khmerBaseline + khmerPaint.descent()
        canvas.drawText(text, khmerLeft, khmerBaseline, khmerPaint)

        strokePaint.color = SELECTION_BLUE
        val selected = snapshot.selectedSyllable?.let { snapshot.syllables.getOrNull(it) }
        if (selected != null) {
            strokePaint.strokeWidth = dp(1.5f)
            box.set(
                khmerLeft + advance(selected.start) - dp(3f),
                khmerTop,
                khmerLeft + advance(selected.end) + dp(3f),
                khmerBottom,
            )
            canvas.drawRoundRect(box, dp(5f), dp(5f), strokePaint)
        } else {
            strokePaint.strokeWidth = dp(2f)
            val x = khmerLeft + advance(snapshot.cursor.coerceIn(0, text.length))
            canvas.drawLine(x, khmerTop + dp(2f), x, khmerBottom - dp(2f), strokePaint)
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                dragging = false
                downTarget = when {
                    closeRect.contains(event.x, event.y) -> Target.Close
                    saveRect.contains(event.x, event.y) -> Target.Save
                    event.x > closeRect.right && event.x < saveRect.left -> Target.Word
                    else -> Target.None
                }
                if (downTarget != Target.None) performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                return downTarget != Target.None
            }
            MotionEvent.ACTION_MOVE -> {
                if (downTarget != Target.Word) return true
                if (!dragging && kotlin.math.abs(event.x - downX) > touchSlop) dragging = true
                if (dragging) moveCursorTo(event.x)
                return true
            }
            MotionEvent.ACTION_UP -> {
                val target = downTarget
                downTarget = Target.None
                when (target) {
                    Target.Close -> if (closeRect.contains(event.x, event.y)) onCancel?.invoke()
                    Target.Save -> if (saveRect.contains(event.x, event.y) && snapshot.canSave) onSave?.invoke()
                    Target.Word -> if (!dragging) tapWord(event.x)
                    Target.None -> Unit
                }
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                downTarget = Target.None
                return true
            }
        }
        return super.onTouchEvent(event)
    }

    // A tap inside a syllable selects it (a second tap on it lets go); a tap near a syllable
    // edge or beside the word moves the cursor there.
    private fun tapWord(x: Float) {
        val syllables = snapshot.syllables
        val local = x - khmerLeft
        val hit = syllables.indexOfFirst { local >= advance(it.start) && local < advance(it.end) }
        val nearEdge = syllables.getOrNull(hit)?.let {
            val start = advance(it.start)
            val end = advance(it.end)
            val edge = minOf(dp(EDGE_DP), (end - start) / 4f)
            local - start < edge || end - local < edge
        } ?: true
        if (nearEdge || hit == snapshot.selectedSyllable) {
            moveCursorTo(x)
        } else {
            onSelectSyllable?.invoke(hit)
        }
    }

    private fun moveCursorTo(x: Float) {
        val index = nearestOffset(x - khmerLeft)
        if (index != snapshot.cursor || snapshot.selectedSyllable != null) onSetCursor?.invoke(index)
    }

    private fun nearestOffset(local: Float): Int {
        val text = snapshot.text
        var best = 0
        var bestDistance = Float.MAX_VALUE
        for (offset in 0..text.length) {
            val distance = kotlin.math.abs(advance(offset) - local)
            if (distance < bestDistance) {
                best = offset
                bestDistance = distance
            }
        }
        return best
    }

    // Width of the Khmer text up to char `offset`, as shaped (a mark inside a cluster lands
    // within the cluster).
    private fun advance(offset: Int): Float {
        val text = snapshot.text
        if (text.isEmpty()) return 0f
        return khmerPaint.getRunAdvance(text, 0, text.length, 0, text.length, false, offset.coerceIn(0, text.length))
    }

    private fun dp(value: Float): Float = value * density
    private fun sp(value: Float): Float =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, value, resources.displayMetrics)

    companion object {
        const val SELECTION_BLUE = 0xFF4A90E2.toInt()
        private const val EDGE_DP = 6f
    }
}
