package com.khmerime.views

import com.khmerime.R
import android.content.res.Configuration
import com.khmerime.input.KhmerRenderState
import com.khmerime.input.NextWordItem
import com.khmerime.layout.KeyboardPresentationSpec
import com.khmerime.layout.QuickAccessItem
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.util.AttributeSet
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.TextView

class PreeditStripView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : LinearLayout(context, attrs) {

    private val romanRow = TextView(context)
    private var isDark: Boolean = isKeyboardDark(context, resources.configuration)
    private val khmerRow = LinearLayout(context)
    private val khmerRowPool = ViewPool<TextView>(
        createChild = {
            TextView(context).apply {
                setPadding(8.dp, 0, 8.dp, 0)
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                )
            }
        },
        addChild = { khmerRow.addView(it) },
        setVisible = { view, visible -> view.visibility = if (visible) View.VISIBLE else View.GONE },
    )

    // The next-word row: chips sized to their words inside a horizontal scroller. Shown instead
    // of khmerRow while the idle words are up.
    private val wordRow = LinearLayout(context)
    private val wordScroll = HorizontalScrollView(context)
    private val wordPool = ViewPool<TextView>(
        createChild = {
            TextView(context).apply {
                setSingleLine(true)
                minWidth = 48.dp
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.MATCH_PARENT,
                )
            }
        },
        addChild = { wordRow.addView(it) },
        setVisible = { view, visible -> view.visibility = if (visible) View.VISIBLE else View.GONE },
    )

    var onSegmentFocused: ((Int) -> Unit)? = null

    // ✎ at the strip's right end while composing: opens spell mode on the current guess.
    var onSpell: (() -> Unit)? = null
    private var pencilVisible = false
    private var pencilDown = false
    private val pencilGlyph = "✎"
    private val pencilPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 22f, resources.displayMetrics)
    }
    private val pencilWidth: Int get() = 48.dp

    init {
        orientation = VERTICAL
        addView(romanRow, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).also { it.topMargin = 4.dp })
        addView(khmerRow, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).also { it.bottomMargin = 4.dp })
        wordScroll.isHorizontalScrollBarEnabled = false
        wordScroll.overScrollMode = OVER_SCROLL_NEVER
        wordScroll.isFillViewport = true
        wordScroll.visibility = GONE
        wordRow.orientation = HORIZONTAL
        wordRow.gravity = Gravity.CENTER
        wordScroll.addView(wordRow, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
        ))
        addView(wordScroll, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            0,
            1f,
        ))
        romanRow.textSize = 12f
        setRole(romanRow, TextRole.Secondary)
        romanRow.gravity = Gravity.CENTER
        romanRow.setSingleLine(true)
        khmerRow.orientation = HORIZONTAL
        khmerRow.gravity = Gravity.CENTER
        setWillNotDraw(false)
    }

    // romanCursor: the handler's roman cursor (null = at the end); drawn as an amber | in the roman row.
    fun render(state: KhmerRenderState, romanHint: String, romanCursor: Int? = null) {
        showCompositionLayout()
        setPencilVisible(romanHint.isNotEmpty() || state.segments.isNotEmpty())
        romanRow.text = withCaret(
            KeyboardPresentationSpec.romanRowText(state, romanHint),
            KeyboardPresentationSpec.romanRowCaretOffset(state, romanHint, romanCursor),
        )
        renderKhmerRow(state)
    }

    fun clear() {
        setPencilVisible(false)
        romanRow.text = ""
        khmerRowPool.sync(0)
        hideWordRow()
    }

    // The roman line is already immediate typing feedback. Keep the last decoded
    // Khmer row visible while the next decode is pending, but remove its stale tap
    // targets until render() replaces it with choices for the new composition.
    fun showPendingRoman(romanHint: String, romanCursor: Int? = null) {
        showCompositionLayout()
        setPencilVisible(romanHint.isNotEmpty())
        romanRow.text = withCaret(
            romanHint,
            KeyboardPresentationSpec.romanRowCaretOffset(KhmerRenderState(), romanHint, romanCursor),
        )
        for (index in 0 until khmerRow.childCount) {
            khmerRow.getChildAt(index).setOnClickListener(null)
        }
    }

    private fun withCaret(text: String, offset: Int?): CharSequence {
        if (offset == null) return text
        val spanned = android.text.SpannableStringBuilder(text).insert(offset, CARET)
        spanned.setSpan(
            android.text.style.ForegroundColorSpan(resources.getColor(R.color.brand_amber, context.theme)),
            offset,
            offset + CARET.length,
            android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
        )
        return spanned
    }

    fun showIdleShortcuts(items: List<QuickAccessItem>, onSelected: (QuickAccessItem) -> Unit) {
        val labels = beginIdleRow(items.size)
        labels.forEachIndexed { index, label ->
            val item = items[index]
            label.text = item.displayText
            label.contentDescription = item.accessibilityLabel ?: item.displayText
            label.setOnClickListener { onSelected(item) }
        }
    }

    // The next-word row: one chip per word, each as wide as its word, in a row that scrolls
    // sideways when the chips overflow. Separation is view margin; the chip text is the word
    // alone. Only a learned word answers a long-press.
    fun showIdleWords(
        items: List<NextWordItem>,
        onTap: (String) -> Unit,
        onLongPress: (NextWordItem, View) -> Unit,
    ) {
        setPencilVisible(false)
        romanRow.visibility = GONE
        khmerRow.visibility = GONE
        wordScroll.visibility = VISIBLE
        val labels = wordPool.sync(items.size)
        labels.forEachIndexed { index, label ->
            val item = items[index]
            styleIdleLabel(label)
            label.setPadding(WORD_PADDING.dp, 0, WORD_PADDING.dp, 0)
            label.layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.MATCH_PARENT,
            ).also { it.setMargins(WORD_GAP.dp, 0, WORD_GAP.dp, 0) }
            label.text = item.text
            label.contentDescription = item.text
            label.setOnClickListener { onTap(item.text) }
            if (item.learned) {
                label.setOnLongClickListener {
                    onLongPress(item, label)
                    true
                }
            }
        }
        wordScroll.scrollTo(0, 0)
    }

    private fun hideWordRow() {
        wordPool.sync(0)
        wordScroll.visibility = GONE
        khmerRow.visibility = VISIBLE
    }

    // The idle digits: hides the roman line, then sizes `count` equal-width labels with the idle
    // styling and tap feedback. Listeners from the previous render are cleared.
    private fun beginIdleRow(count: Int): List<TextView> {
        setPencilVisible(false)
        romanRow.visibility = GONE
        hideWordRow()
        val labels = khmerRowPool.sync(count)
        labels.forEach { label ->
            styleIdleLabel(label)
            label.setPadding(0, 0, 0, 0)
            label.layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.MATCH_PARENT,
                1f,
            )
        }
        khmerRow.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            0,
            1f,
        )
        return labels
    }

    // Idle-row look and tap feedback shared by the digits and the words.
    private fun styleIdleLabel(label: TextView) {
        label.gravity = Gravity.CENTER
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
        setRole(label, TextRole.Primary)
        label.typeface = Typeface.create("sans-serif", Typeface.NORMAL)
        label.paintFlags = label.paintFlags and Paint.UNDERLINE_TEXT_FLAG.inv()
        label.setOnLongClickListener(null)
        label.isLongClickable = false
        label.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    view.animate().alpha(0.65f).setDuration(80).start()
                }
                MotionEvent.ACTION_UP,
                MotionEvent.ACTION_CANCEL ->
                    view.animate().alpha(1f).setDuration(220).start()
            }
            false
        }
    }

    private fun showCompositionLayout() {
        hideWordRow()
        romanRow.visibility = VISIBLE
        khmerRow.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).also { it.bottomMargin = 4.dp }
    }

    private fun renderKhmerRow(state: KhmerRenderState) {
        val texts = KeyboardPresentationSpec.segmentKhmerTexts(state)
        val focusedIdx = KeyboardPresentationSpec.focusedSegmentIndex(state)
        val personal = KeyboardPresentationSpec.stripShowsPersonal(state)

        if (texts.isEmpty()) {
            val candidate = state.candidates.getOrNull(state.selectedIndex ?: 0) ?: ""
            if (candidate.isEmpty()) {
                khmerRowPool.sync(0)
            } else {
                styleCandidateLabel(khmerRowPool.sync(1)[0], candidate)
                if (personal) markPersonal(khmerRowPool.sync(1)[0])
            }
        } else {
            val labels = khmerRowPool.sync(texts.size)
            texts.forEachIndexed { idx, text ->
                styleSegmentLabel(labels[idx], text, idx, focused = idx == focusedIdx)
            }
            if (personal) markPersonal(labels[0])
        }
    }

    // ★ before a saved personal word, in the same accent as the candidate chips.
    private fun markPersonal(label: TextView) {
        val marked = android.text.SpannableString("$PERSONAL_MARKER${label.text}")
        marked.setSpan(
            android.text.style.ForegroundColorSpan(SuggestionMarker.PERSONAL_COLOR),
            0,
            PERSONAL_MARKER.length,
            android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
        )
        label.text = marked
    }

    private fun styleSegmentLabel(label: TextView, text: String, index: Int, focused: Boolean) {
        restoreCompositionLabelLayout(label)
        label.text = text
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
        setRole(label, if (focused) TextRole.Primary else TextRole.Secondary)
        label.setTypeface(label.typeface, if (focused) Typeface.BOLD else Typeface.NORMAL)
        label.paintFlags = if (focused) {
            label.paintFlags or Paint.UNDERLINE_TEXT_FLAG
        } else {
            label.paintFlags and Paint.UNDERLINE_TEXT_FLAG.inv()
        }
        label.setOnClickListener { onSegmentFocused?.invoke(index) }
    }

    private fun styleCandidateLabel(label: TextView, text: String) {
        restoreCompositionLabelLayout(label)
        label.text = text
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
        setRole(label, TextRole.Primary)
        label.setTypeface(label.typeface, Typeface.BOLD)
        label.paintFlags = label.paintFlags and Paint.UNDERLINE_TEXT_FLAG.inv()
        // A single word has no segments, so tapping it commits the shown candidate
        // directly (the handler's focusSegment treats no-segments as commit).
        label.setOnClickListener { onSegmentFocused?.invoke(0) }
    }

    private fun restoreCompositionLabelLayout(label: TextView) {
        label.animate().cancel()
        label.alpha = 1f
        label.setOnTouchListener(null)
        label.setOnLongClickListener(null)
        label.isLongClickable = false
        label.gravity = Gravity.NO_GRAVITY
        label.setPadding(8.dp, 0, 8.dp, 0)
        label.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        )
    }

    private fun setPencilVisible(visible: Boolean) {
        if (visible == pencilVisible) return
        pencilVisible = visible
        // Equal room both sides keeps the word centred and clear of ✎.
        val side = if (visible) pencilWidth else 0
        setPadding(side, 0, side, 0)
        contentDescription = if (visible) context.getString(R.string.spell_open) else null
        invalidate()
    }

    override fun dispatchDraw(canvas: Canvas) {
        super.dispatchDraw(canvas)
        if (!pencilVisible) return
        pencilPaint.color = colorFor(TextRole.Secondary)
        if (pencilDown) pencilPaint.alpha = 110
        val cx = width - pencilWidth / 2f
        val baseline = height / 2f - (pencilPaint.descent() + pencilPaint.ascent()) / 2f
        canvas.drawText(pencilGlyph, cx, baseline, pencilPaint)
    }

    private fun inPencil(x: Float): Boolean = pencilVisible && x >= width - pencilWidth

    // Touches on ✎ never reach the segment labels underneath.
    override fun onInterceptTouchEvent(ev: MotionEvent): Boolean =
        ev.actionMasked == MotionEvent.ACTION_DOWN && inPencil(ev.x)

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!inPencil(event.x)) return false
                pencilDown = true
                performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                invalidate()
                return true
            }
            MotionEvent.ACTION_UP -> {
                if (!pencilDown) return false
                pencilDown = false
                invalidate()
                if (inPencil(event.x) && event.y in 0f..height.toFloat()) onSpell?.invoke()
                return true
            }
            MotionEvent.ACTION_CANCEL -> {
                pencilDown = false
                invalidate()
                return true
            }
        }
        return pencilDown
    }

    // Text colors follow the theme the view was last told about, not the one
    // it saw when a label was filled in: a light→dark switch that lands after
    // the idle digits were drawn otherwise leaves them black on the dark keyboard.
    private enum class TextRole { Primary, Secondary }

    private fun setRole(label: TextView, role: TextRole) {
        label.setTag(R.id.preedit_text_role, role)
        label.setTextColor(colorFor(role))
    }

    private fun colorFor(role: TextRole): Int = when (role) {
        TextRole.Primary -> if (isDark) 0xFFFFFFFF.toInt() else 0xFF111111.toInt()
        TextRole.Secondary -> if (isDark) 0xFFAAAAAA.toInt() else 0xFF666666.toInt()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val dark = isKeyboardDark(context, newConfig)
        if (dark == isDark) return
        isDark = dark
        for (label in listOf(romanRow) + (0 until khmerRow.childCount).map { khmerRow.getChildAt(it) } +
            (0 until wordRow.childCount).map { wordRow.getChildAt(it) }) {
            val role = label.getTag(R.id.preedit_text_role) as? TextRole ?: continue
            (label as TextView).setTextColor(colorFor(role))
        }
    }

    private val Int.dp: Int
        get() = (this * resources.displayMetrics.density).toInt()

    private companion object {
        const val PERSONAL_MARKER = "★ "
        const val CARET = "|"
        const val WORD_GAP = 3
        const val WORD_PADDING = 14
    }
}
