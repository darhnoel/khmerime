package com.khmerime.views

import android.content.Context
import android.content.ContextWrapper
import android.content.res.Configuration
import android.view.ContextThemeWrapper

// A context whose night mode is forced to the light or dark mode chosen in Settings, whatever
// the phone is set to. Everything else (size, density, locale) comes from `base`. Views built
// from it read `resources.configuration` as before, so the colour code needs no flag.
class ForcedModeContext(base: Context, val dark: Boolean) :
    ContextThemeWrapper(base, base.applicationInfo.theme) {
    init {
        val night = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
        applyOverrideConfiguration(
            Configuration().apply {
                uiMode = (base.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
            },
        )
    }
}

fun keyboardContext(base: Context, dark: Boolean): Context = ForcedModeContext(base, dark)

// Whether a view should draw dark. A forced choice wins; otherwise follow `config`, the
// configuration the window hands the view (the phone's), as before.
fun isKeyboardDark(context: Context, config: Configuration): Boolean {
    val forced = generateSequence(context) { (it as? ContextWrapper)?.baseContext }
        .filterIsInstance<ForcedModeContext>()
        .firstOrNull()
    return forced?.dark
        ?: ((config.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES)
}
