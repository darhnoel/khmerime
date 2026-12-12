package com.khmerime.views

// Which key currently owns the single key preview popup. With fast, overlapping
// taps a newer key claims the popup before the older key is released; the older
// key's release must then leave the newer preview alone.
class PreviewOwner<T : Any> {
    private var current: T? = null

    fun claim(key: T) {
        current = key
    }

    /** True if [key] owned the preview, which should now hide. */
    fun release(key: T): Boolean {
        if (current !== key) return false
        current = null
        return true
    }
}
