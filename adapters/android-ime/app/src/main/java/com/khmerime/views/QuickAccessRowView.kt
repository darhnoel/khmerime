package com.khmerime.views

import android.content.Context
import android.content.res.Configuration
import android.util.AttributeSet
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.widget.LinearLayout
import android.widget.TextView
import com.khmerime.layout.QuickAccessItem

// Idle marks row (។ ៕ ៖ …), as on iOS (CandidateRowView.showQuickAccess): plain
// 18sp characters straight on the keyboard glass, all marks sharing the width
// equally, no chip behind each one.
class QuickAccessRowView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : LinearLayout(context, attrs) {

    private var isDark = isNight(resources.configuration)

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
    }

    fun show(items: List<QuickAccessItem>, onSelected: (QuickAccessItem) -> Unit) {
        while (childCount < items.size) addView(newLabel())
        while (childCount > items.size) removeViewAt(childCount - 1)
        items.forEachIndexed { index, item ->
            val label = getChildAt(index) as TextView
            label.text = item.displayText
            label.contentDescription = item.accessibilityLabel ?: item.displayText
            label.setOnClickListener { onSelected(item) }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        isDark = isNight(newConfig)
        for (index in 0 until childCount) (getChildAt(index) as TextView).setTextColor(textColor())
    }

    private fun newLabel(): TextView = TextView(context).apply {
        layoutParams = LayoutParams(0, LayoutParams.MATCH_PARENT, 1f)
        gravity = Gravity.CENTER
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
        setTextColor(textColor())
        // Same tap feedback as the idle digit row above it.
        setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    view.animate().alpha(0.65f).setDuration(80).start()
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL ->
                    view.animate().alpha(1f).setDuration(220).start()
            }
            false
        }
    }

    private fun textColor(): Int = if (isDark) 0xFFFFFFFF.toInt() else 0xFF111111.toInt()

    private fun isNight(config: Configuration): Boolean =
        (config.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
}
