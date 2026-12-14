package com.khmerime

import com.khmerime.input.Cancellable
import com.khmerime.input.KhmerDispatcher

// Test double for a busy device: session work and main work wait in their queues until the
// test drains them, like a session executor still decoding and a main Looper that has not
// caught up. Keys sent before drain() all land in the window where earlier session work is
// still running. Delayed work (the debounced decode) waits until runDelayed().
class QueuedTestDispatcher : KhmerDispatcher {
    private val session = ArrayDeque<() -> Unit>()
    private val main = ArrayDeque<() -> Unit>()
    private val delayed = mutableListOf<() -> Unit>()

    override fun onSession(work: () -> Unit) = session.addLast(work)

    override fun onMain(work: () -> Unit) = main.addLast(work)

    override fun afterDelay(millis: Long, work: () -> Unit): Cancellable {
        delayed.add(work)
        return Cancellable { delayed.removeAll { it === work } }
    }

    // Runs the session queue in order, then the main queue in order, until both are empty.
    fun drain() {
        while (true) {
            val work = session.removeFirstOrNull() ?: main.removeFirstOrNull() ?: return
            work()
        }
    }

    // The typing pause elapses: fire the delayed work still pending, then drain.
    fun runDelayed() {
        val due = delayed.toList()
        delayed.clear()
        due.forEach { it() }
        drain()
    }
}
