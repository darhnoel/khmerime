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
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.khmerime.input.KeyboardAppearance
import com.khmerime.input.KeyboardAppearancePreference
import com.khmerime.input.LearnedWordsStore
import com.khmerime.input.NextWordPreference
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

        // Next-word predictions on the first row (default on). The keyboard reads it at its next
        // render; off keeps the digits there.
        view.findViewById<Switch>(R.id.settingsNextWordSwitch)?.let { toggle ->
            val ctx = view.context
            toggle.isChecked = NextWordPreference.isEnabled(ctx)
            toggle.setOnCheckedChangeListener { _, checked -> NextWordPreference.setEnabled(ctx, checked) }
        }

        // Clear word history: after a confirm, the learned words file is emptied. The keyboard
        // takes the empty file the next time it opens, and never writes over it.
        view.findViewById<View>(R.id.settingsClearHistoryRow)?.setOnClickListener { confirmClearHistory() }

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

    private fun confirmClearHistory() {
        val ctx = context ?: return
        MaterialAlertDialogBuilder(ctx)
            .setTitle(R.string.clear_history_title)
            .setMessage(R.string.clear_history_message)
            .setNegativeButton(R.string.clear_history_cancel, null)
            .setPositiveButton(R.string.clear_history_confirm) { _, _ -> clearHistory(ctx.applicationContext.filesDir) }
            .show()
    }

    // The write syncs to flash, so it runs off the main thread. A failed write leaves the file
    // as it was.
    private fun clearHistory(filesDir: java.io.File) {
        Thread({
            try {
                LearnedWordsStore(filesDir).clear()
            } catch (_: java.io.IOException) {
                // Nothing cleared.
            }
        }, "khmer-clear-history").start()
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
