package io.github.kailian5922.agy_go.performance

/** Device hardware facts for adaptive defaults (no runtime Node/bun bloat injection). */
data class DeviceProfile(
    val lowRam: Boolean? = null,
    val totalMemoryBytes: Long? = null,
    val cpuCores: Int? = null,
    val availableProcessors: Int? = null,
    val cpuMaxKhz: List<Long?> = emptyList(),
    val sdkInt: Int = 0,
    val mediaPerformanceClass: Int? = null,
    val maxRefreshRateHz: Float? = null,
    val cached: Boolean = false,
    val measuredAtMs: Long? = null,
) {
    val tier: DeviceTier get() = PerformanceRules.classify(this)

    fun toMap(): Map<String, Any?> = mapOf(
        "policyVersion" to PerformanceRules.VERSION,
        "tier" to tier.wire,
        "reasons" to PerformanceRules.reasons(this),
        "lowRam" to lowRam,
        "totalMemoryBytes" to totalMemoryBytes,
        "cpuCores" to cpuCores,
        "availableProcessors" to availableProcessors,
        "cpuMaxKhz" to cpuMaxKhz,
        "sdkInt" to sdkInt,
        "mediaPerformanceClass" to mediaPerformanceClass,
        "maxRefreshRateHz" to maxRefreshRateHz?.toDouble(),
        "cached" to cached,
        "measuredAtMs" to measuredAtMs,
    )
}

enum class DeviceTier(val wire: String) { LOW("low"), MEDIUM("medium"), HIGH("high") }

object PerformanceRules {
    const val VERSION = 1
    const val MIB = 1024L * 1024
    const val LOW_MEMORY_BYTES = 5L * 1024 * MIB
    const val MAX_CPUS = 128

    fun cacheKey(sdkInt: Int, fingerprint: String): String = "$VERSION|$sdkInt|$fingerprint"

    fun cachedProfile(raw: Map<String, Any?>, sdkInt: Int): DeviceProfile? {
        if ((raw["policyVersion"] as? Number)?.toInt() != VERSION ||
            (raw["sdkInt"] as? Number)?.toInt() != sdkInt
        ) {
            return null
        }
        fun whole(key: String): Long? = (raw[key] as? Number)?.toLong()?.takeIf { it > 0 }
        return DeviceProfile(
            lowRam = raw["lowRam"] as? Boolean,
            totalMemoryBytes = whole("totalMemoryBytes"),
            cpuCores = whole("cpuCores")?.takeIf { it <= MAX_CPUS }?.toInt(),
            cpuMaxKhz = (raw["cpuMaxKhz"] as? List<*>)?.take(MAX_CPUS)?.map {
                (it as? Number)?.toLong()?.takeIf { n -> n > 0 }
            }.orEmpty(),
            sdkInt = sdkInt,
            mediaPerformanceClass = (raw["mediaPerformanceClass"] as? Number)?.toInt()?.takeIf { it >= 0 },
            maxRefreshRateHz = (raw["maxRefreshRateHz"] as? Number)?.toFloat()?.takeIf { it > 0f },
            measuredAtMs = whole("measuredAtMs"),
        )
    }

    fun classify(p: DeviceProfile): DeviceTier = when {
        p.lowRam == true -> DeviceTier.LOW
        p.totalMemoryBytes != null && p.totalMemoryBytes in 1 until LOW_MEMORY_BYTES -> DeviceTier.LOW
        p.cpuCores != null && p.cpuCores in 1..2 -> DeviceTier.LOW
        (p.totalMemoryBytes ?: 0) >= LOW_MEMORY_BYTES &&
            (p.cpuCores ?: 0) >= 4 &&
            p.sdkInt >= 31 &&
            ((p.mediaPerformanceClass ?: 0) >= 31 || (p.maxRefreshRateHz ?: 0f) >= 90f) -> DeviceTier.HIGH
        else -> DeviceTier.MEDIUM
    }

    fun reasons(p: DeviceProfile): List<String> = buildList {
        if (p.lowRam == true) add("android_low_ram")
        if (p.totalMemoryBytes != null && p.totalMemoryBytes in 1 until LOW_MEMORY_BYTES) add("memory_below_5_gib")
        if (p.cpuCores != null && p.cpuCores in 1..2) add("at_most_two_cores")
        if (isEmpty()) {
            add(
                if (classify(p) == DeviceTier.HIGH) {
                    "high_capacity_device"
                } else {
                    "standard_capacity_device"
                },
            )
        }
    }

    fun lightweight(tier: DeviceTier, mode: String?, thermal: Boolean = false): Boolean =
        thermal || when (mode) {
            "full" -> false
            "light" -> true
            else -> tier == DeviceTier.LOW
        }
}
