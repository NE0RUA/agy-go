package io.github.kailian5922.agy_go.performance

/**
 * Pure monotonic-clock thermal throttling state machine with 30s cooldown hysteresis
 * and proactive Android 11+ `getThermalHeadroom` pre-throttle protection.
 */
class ThermalPolicy(private val recoveryMs: Long = RECOVERY_MS) {
    var status: Int? = null
        private set
    var headroom: Float? = null
        private set
    var powerSave: Boolean = false
        private set
    var lightweight: Boolean = false
        private set
    var coolSince: Long? = null
        private set

    val recoveryAt: Long? get() = coolSince?.let { it + recoveryMs }

    fun update(value: Int, now: Long): Boolean {
        if (value !in 0..6) return false
        val before = snapshot()
        status = value
        recompute(now)
        return snapshot() != before
    }

    fun updateHeadroom(value: Float?, now: Long): Boolean {
        if (value == null || value.isNaN() || value < 0f) return false
        val before = snapshot()
        headroom = value
        recompute(now)
        return snapshot() != before
    }

    fun updatePowerSave(enabled: Boolean, now: Long): Boolean {
        val before = snapshot()
        powerSave = enabled
        recompute(now)
        return snapshot() != before
    }

    fun advance(now: Long): Boolean {
        val since = coolSince ?: return false
        if (isHot() || now < since || now - since < recoveryMs) return false
        lightweight = false
        coolSince = null
        return true
    }

    private fun isHot(): Boolean {
        val hotStatus = (status ?: 0) >= MODERATE
        val hotHeadroom = headroom?.let { it >= HEADROOM_ENTER } == true
        return hotStatus || hotHeadroom || powerSave
    }

    private fun isCool(): Boolean {
        val statusCool = status == null || status!! < MODERATE
        val headroomCool = headroom == null || headroom!! < HEADROOM_EXIT
        return statusCool && headroomCool && !powerSave
    }

    private fun recompute(now: Long) {
        if (isHot()) {
            lightweight = true
            coolSince = null
        } else if (lightweight && isCool()) {
            if (coolSince == null) {
                coolSince = now
            }
            advance(now)
        }
    }

    fun toMap(supported: Boolean, listening: Boolean): Map<String, Any?> = mapOf(
        "supported" to supported,
        "listening" to listening,
        "status" to status,
        "headroom" to headroom?.toDouble(),
        "powerSave" to powerSave,
        "lightweight" to lightweight,
        "coolSinceUptimeMs" to coolSince,
        "recoveryAfterMs" to recoveryMs,
    )

    private fun snapshot(): List<Any?> = listOf(status, headroom, powerSave, lightweight, coolSince)

    companion object {
        const val MODERATE = 2
        const val HEADROOM_ENTER = 0.90f
        const val HEADROOM_EXIT = 0.78f
        const val RECOVERY_MS = 30_000L
    }
}
