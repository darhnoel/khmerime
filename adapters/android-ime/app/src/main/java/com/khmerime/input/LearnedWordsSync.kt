package com.khmerime.input

import java.io.IOException
import java.util.concurrent.Executor

// LearnedWordsSync
// ================
// Moves the learned words between the session and LearnedWordsStore. The session is read and
// written on the session queue; the file is read and written on `io`, a single-thread executor
// that keeps every store call in order and off the main thread (a save syncs the file to flash).
// A failed read or write is skipped: the keyboard keeps typing with what the session holds.

class LearnedWordsSync(
    private val store: LearnedWordsStore,
    private val dispatcher: KhmerDispatcher,
    private val io: Executor,
) {

    // Hands the session the file when it changed since the last look (the first look included;
    // the app's Settings may have cleared it). `adopted` runs on main once the session holds the
    // file's words; an unchanged file adopts nothing and `adopted` does not run.
    fun load(session: KhmerImeSession, adopted: (() -> Unit)? = null) {
        io.execute {
            val tsv = try {
                store.loadIfChanged()
            } catch (_: IOException) {
                null
            } ?: return@execute
            dispatcher.onSession {
                session.setLearnedWords(tsv)
                if (adopted != null) dispatcher.onMain(adopted)
            }
        }
    }

    // Writes the learned words when they changed since the last write. A file changed on disk
    // since the last look (the app's Forget card) wins: the session takes its contents instead.
    fun save(session: KhmerImeSession) {
        dispatcher.onSession {
            if (!session.takeLearnedChanged()) return@onSession
            val tsv = session.learnedWordsTsv()
            io.execute {
                val current = try {
                    store.save(tsv)
                } catch (_: IOException) {
                    null
                } ?: return@execute
                dispatcher.onSession { session.setLearnedWords(current) }
            }
        }
    }
}
