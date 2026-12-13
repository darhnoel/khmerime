package com.khmerime.dashboard

import com.khmerime.R

import android.content.Intent
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.RadioGroup
import android.widget.Switch
import android.widget.TextView
import androidx.fragment.app.Fragment
import com.khmerime.input.KeyboardAppearance
import com.khmerime.input.KeyboardAppearancePreference
import com.khmerime.input.PersonalWordsStore
import com.khmerime.input.SmartModePreference

class SettingsFragment : Fragment() {

    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, savedInstanceState: Bundle?): View? {
        return inflater.inflate(R.layout.fragment_settings, container, false)
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        view.findViewById<TextView>(R.id.settingsVersionValue)?.text = getVersionString()

        // Standard/Smart toggle. Persisted; the IME reads it on onStartInput. Inert without a
        // registered provider (OSS build), so flipping it has no effect there.
        view.findViewById<Switch>(R.id.settingsSmartModeSwitch)?.let { toggle ->
            val ctx = view.context
            toggle.isChecked = SmartModePreference.isEnabled(ctx)
            toggle.setOnCheckedChangeListener { _, checked -> SmartModePreference.setEnabled(ctx, checked) }
        }

        // Saved personal words: the count here, the list in its own screen.
        view.findViewById<View>(R.id.settingsCustomWordsRow)?.setOnClickListener {
            startActivity(Intent(it.context, SavedWordsActivity::class.java))
        }

        // Keyboard light/dark choice. The keyboard reads it the next time it opens.
        view.findViewById<RadioGroup>(R.id.settingsAppearanceGroup)?.let { group ->
            val ctx = view.context
            val buttons = mapOf(
                KeyboardAppearance.System to R.id.settingsAppearanceSystem,
                KeyboardAppearance.Light to R.id.settingsAppearanceLight,
                KeyboardAppearance.Dark to R.id.settingsAppearanceDark,
            )
            group.check(buttons.getValue(KeyboardAppearancePreference.get(ctx)))
            group.setOnCheckedChangeListener { _, checkedId ->
                buttons.entries.firstOrNull { it.value == checkedId }?.let {
                    KeyboardAppearancePreference.set(ctx, it.key)
                }
            }
        }
    }

    // The saved-words count may have changed in the list or from the keyboard.
    override fun onResume() {
        super.onResume()
        val ctx = context ?: return
        val words = try {
            PersonalWordsStore(ctx.filesDir).load().size
        } catch (_: java.io.IOException) {
            null
        }
        view?.findViewById<TextView>(R.id.settingsCustomWordsCount)?.text = words?.toString().orEmpty()
    }

    private fun getVersionString(): String {
        val context = context ?: return "1.0 (1)"
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        return "${info.versionName} (${info.longVersionCode})"
    }
}
