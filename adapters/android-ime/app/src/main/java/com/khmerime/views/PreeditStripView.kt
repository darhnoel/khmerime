package com.khmerime.views

import com.khmerime.R
import android.content.res.Configuration
import com.khmerime.input.KhmerRenderState
import com.khmerime.layout.KeyboardPresentationSpec
import com.khmerime.layout.QuickAccessItem
import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.util.AttributeSet
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView

class PreeditStripView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : LinearLayout(context, attrs) {

    private val romanRow = TextView(context)
    private var isDark: Boolean = isNight(resources.configuration)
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

    var onSegmentFocused: ((Int) -> Unit)? = null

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
        romanRow.textSize = 12f
        setRole(romanRow, TextRole.Secondary)
        romanRow.gravity = Gravity.CENTER
        romanRow.setSingleLine(true)
        khmerRow.orientation = HORIZONTAL
        khmerRow.gravity = Gravity.CENTER
    }

    fun render(state: KhmerRenderState, romanHint: String) {
        showCompositionLayout()
        romanRow.text = KeyboardPresentationSpec.romanRowText(state, romanHint)
        renderKhmerRow(state)
    }

    fun clear() {
        romanRow.text = ""
        khmerRowPool.sync(0)
    }

    // The roman line is already immediate typing feedback. Keep the last decoded
    // Khmer row visible while the next decode is pending, but remove its stale tap
    // targets until render() replaces it with choices for the new composition.
    fun showPendingRoman(romanHint: String) {
        showCompositionLayout()
        romanRow.text = romanHint
        for (index in 0 until khmerRow.childCount) {
            khmerRow.getChildAt(index).setOnClickListener(null)
        }
    }

    fun showIdleShortcuts(items: List<QuickAccessItem>, onSelected: (QuickAccessItem) -> Unit) {
        romanRow.visibility = GONE
        val labels = khmerRowPool.sync(items.size)
        labels.forEachIndexed { index, label ->
            val item = items[index]
            label.text = item.displayText
            label.contentDescription = item.accessibilityLabel ?: item.displayText
            label.gravity = Gravity.CENTER
            label.setPadding(0, 0, 0, 0)
            label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            setRole(label, TextRole.Primary)
            label.typeface = Typeface.create("sans-serif", Typeface.NORMAL)
            label.paintFlags = label.paintFlags and Paint.UNDERLINE_TEXT_FLAG.inv()
            label.layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.MATCH_PARENT,
                1f,
            )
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
            label.setOnClickListener { onSelected(item) }
        }
        khmerRow.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            0,
            1f,
        )
    }

    private fun showCompositionLayout() {
        romanRow.visibility = VISIBLE
        khmerRow.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).also { it.bottomMargin = 4.dp }
    }

    private fun renderKhmerRow(state: KhmerRenderState) {
        val texts = KeyboardPresentationSpec.segmentKhmerTexts(state)
        val focusedIdx = KeyboardPresentationSpec.focusedSegmentIndex(state)

        if (texts.isEmpty()) {
            val candidate = state.candidates.getOrNull(state.selectedIndex ?: 0) ?: ""
            if (candidate.isEmpty()) {
                khmerRowPool.sync(0)
            } else {
                styleCandidateLabel(khmerRowPool.sync(1)[0], candidate)
            }
        } else {
            val labels = khmerRowPool.sync(texts.size)
            texts.forEachIndexed { idx, text ->
                styleSegmentLabel(labels[idx], text, idx, focused = idx == focusedIdx)
            }
        }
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
        label.gravity = Gravity.NO_GRAVITY
        label.setPadding(8.dp, 0, 8.dp, 0)
        label.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        )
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
        val dark = isNight(newConfig)
        if (dark == isDark) return
        isDark = dark
        for (label in listOf(romanRow) + (0 until khmerRow.childCount).map { khmerRow.getChildAt(it) }) {
            val role = label.getTag(R.id.preedit_text_role) as? TextRole ?: continue
            (label as TextView).setTextColor(colorFor(role))
        }
    }

    private fun isNight(config: Configuration): Boolean =
        (config.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES

    private val Int.dp: Int
        get() = (this * resources.displayMetrics.density).toInt()
}
