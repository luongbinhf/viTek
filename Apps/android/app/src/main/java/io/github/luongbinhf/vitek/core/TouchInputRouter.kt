package io.github.luongbinhf.vitek.core

/**
 * Pure Kotlin multi-touch pointer router keyed by Android pointerId for rollover typing
 * and zero-dropped-key taps at 120Hz.
 */
class TouchInputRouter {
    private val activeKeys = LinkedHashMap<Int, String>()

    fun pointerDown(pointerId: Int, keyId: String) {
        activeKeys[pointerId] = keyId
    }

    fun pointerMove(pointerId: Int, keyId: String?): Boolean {
        if (keyId == null) return false
        val prev = activeKeys[pointerId]
        if (prev == keyId) return false
        activeKeys[pointerId] = keyId
        return true
    }

    fun pointerUp(pointerId: Int): String? = activeKeys.remove(pointerId)

    fun cancelAll() {
        activeKeys.clear()
    }

    fun currentHighlights(): Set<String> = activeKeys.values.toSet()
}
