package com.khmerime.views

/**
 * Turns a finger's horizontal motion on the space key into cursor steps.
 *
 * A touch is a tap until it travels more than [deadZone] from where it landed.
 * From then on it is a slide: every [step] of travel from the point where the
 * slide started is one step, positive to the right and negative to the left.
 */
class SpaceSlideTracker(private val deadZone: Float, private val step: Float) {
    private var downX = 0f
    private var slideOriginX = 0f
    private var stepsReported = 0

    var isSliding = false
        private set

    fun down(x: Float) {
        downX = x
        isSliding = false
        stepsReported = 0
    }

    /** Returns the signed number of steps gained since the previous call. */
    fun move(x: Float): Int {
        if (!isSliding) {
            if (kotlin.math.abs(x - downX) <= deadZone) return 0
            isSliding = true
            slideOriginX = x
        }
        val total = ((x - slideOriginX) / step).toInt()
        val gained = total - stepsReported
        stepsReported = total
        return gained
    }

    fun up() {
        isSliding = false
        stepsReported = 0
    }
}
