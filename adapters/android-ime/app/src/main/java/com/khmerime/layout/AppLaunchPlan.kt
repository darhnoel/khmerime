package com.khmerime.layout

import android.app.Activity
import android.content.Intent
import com.khmerime.dashboard.DashboardActivity
import com.khmerime.dashboard.SavedWordsActivity

// AppLaunchPlan
// =============
// How the ⚙ and ✎ tools bring the KhmerIME app forward when it may already be running. Each tap
// replaces whatever the app task held, so repeated taps never stack a second copy and Back from
// Saved words lands on the Dashboard.
//   ⚙  a fresh task whose root is the Dashboard (it opens on the Settings tab).
//   ✎  Saved words on top of its manifest parent, the Dashboard (a TaskStackBuilder stack).

sealed interface AppLaunchPlan {
    data class Fresh(val screen: Class<out Activity>, val flags: Int) : AppLaunchPlan
    data class WithParentStack(val screen: Class<out Activity>) : AppLaunchPlan
}

fun appLaunchPlan(action: IdleToolAction): AppLaunchPlan? = when (action) {
    IdleToolAction.OpenSettings -> AppLaunchPlan.Fresh(
        DashboardActivity::class.java,
        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK,
    )
    IdleToolAction.OpenSavedWords -> AppLaunchPlan.WithParentStack(SavedWordsActivity::class.java)
    is IdleToolAction.SetAppearance, IdleToolAction.NextKeyboard, IdleToolAction.StartVoice -> null
}
