package io.github.kailian5922.agy_go.performance

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ThermalPolicyTest {

    @Test
    fun moderateThermalEntersLightweightAndHolds30sHysteresisUntilCoolRecover() {
        val policy = ThermalPolicy(recoveryMs = 30_000L)

        // Light status (1) updates telemetry status while keeping lightweight off
        assertTrue(policy.update(1, 1_000L))
        assertFalse(policy.lightweight)

        // Moderate status (2) immediately triggers lightweight mode
        assertTrue(policy.update(2, 2_000L))
        assertTrue(policy.lightweight)
        assertNull(policy.coolSince)

        // Drop back to light (1) starts 30s cooldown timer, still lightweight until 30s elapse
        assertTrue(policy.update(1, 10_000L))
        assertTrue(policy.lightweight)
        assertEquals(10_000L, policy.coolSince)
        assertEquals(40_000L, policy.recoveryAt)

        // At +29.9s still lightweight
        assertFalse(policy.advance(39_999L))
        assertTrue(policy.lightweight)

        // At +30.0s recovers automatically
        assertTrue(policy.advance(40_000L))
        assertFalse(policy.lightweight)
        assertNull(policy.coolSince)
    }

    @Test
    fun proactiveThermalHeadroomEntersAt90AndExitsBelow78AfterCooldown() {
        val policy = ThermalPolicy(recoveryMs = 30_000L)

        assertTrue(policy.updateHeadroom(0.92f, 5_000L))
        assertTrue(policy.lightweight)

        // 0.82 is between exit (0.78) and enter (0.90), so cooldown does NOT start yet
        assertTrue(policy.updateHeadroom(0.82f, 10_000L))
        assertTrue(policy.lightweight)
        assertNull(policy.coolSince)

        // Dropping below 0.78 starts cooldown
        assertTrue(policy.updateHeadroom(0.75f, 15_000L))
        assertNotNull(policy.coolSince)
        assertTrue(policy.advance(45_000L))
        assertFalse(policy.lightweight)
    }

    @Test
    fun deviceProfileClassifiesSnapdragon8Elite120HzAsHighTier() {
        val xiaomi15 = DeviceProfile(
            lowRam = false,
            totalMemoryBytes = 12L * 1024L * 1024L * 1024L,
            cpuCores = 8,
            sdkInt = 35,
            mediaPerformanceClass = 35,
            maxRefreshRateHz = 120f,
        )
        assertEquals(DeviceTier.HIGH, xiaomi15.tier)
        assertEquals(false, PerformanceRules.lightweight(xiaomi15.tier, "auto", thermal = false))
    }
}
