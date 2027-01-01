package com.example.first1

import org.junit.Assert.*
import org.junit.Test

class LocationPolicyTest {
    @Test fun locateTimeoutIsThirtySeconds() {
        assertEquals(java.util.concurrent.TimeUnit.SECONDS.toNanos(30), LOCATE_TIMEOUT_NANOS)
    }

    @Test fun failurePairs() {
        val unavailable = listOf("no_provider", "provider_disabled", "provider_error", "invalid_response")
        val timeout = listOf("timeout_no_fix", "timeout_inaccurate", "timeout_stale")
        assertEquals((unavailable.map { mapOf("status" to "unavailable", "reason" to it) } +
            timeout.map { mapOf("status" to "timeout", "reason" to it) }).toSet(),
            Failure.values().map { it.response() }.toSet())
    }

    @Test fun firstViolationWins() {
        for (bad in listOf(Double.NaN, Double.NEGATIVE_INFINITY, Double.POSITIVE_INFINITY)) {
            assertEquals(FixResult.INVALID_COORD, classify(bad, 0.0, null, -1))
            assertEquals(FixResult.INVALID_COORD, classify(0.0, bad, 0f, -1))
            assertEquals(FixResult.INVALID_ACCURACY, classify(0.0, 0.0, bad.toFloat(), -1))
        }
        assertEquals(FixResult.INVALID_COORD, classify(-90.1, 0.0, 1f, 0))
        assertEquals(FixResult.INVALID_COORD, classify(0.0, 180.1, 1f, 0))
        assertEquals(FixResult.NO_ACCURACY, classify(0.0, 0.0, null, -1))
        assertEquals(FixResult.ZERO_ACCURACY, classify(0.0, 0.0, 0f, -1))
        assertEquals(FixResult.OVER_20M, classify(0.0, 0.0, 21f, -1))
        assertEquals(FixResult.FUTURE, classify(0.0, 0.0, 20f, -1))
        assertEquals(FixResult.STALE, classify(0.0, 0.0, 20f, 5_000_000_001))
        assertEquals(FixResult.ACCEPTED, classify(-90.0, 180.0, 20f, 5_000_000_000))
    }

    @Test fun timeoutPriority() {
        assertEquals(Failure.TIMEOUT_NO_FIX, timeoutReason(emptySet()))
        val invalid = setOf(FixResult.INVALID_COORD)
        assertEquals(Failure.INVALID_RESPONSE, timeoutReason(invalid))
        for (age in listOf(FixResult.STALE, FixResult.FUTURE)) {
            assertEquals(Failure.TIMEOUT_STALE, timeoutReason(invalid + age))
            for (accuracy in listOf(FixResult.ZERO_ACCURACY, FixResult.INVALID_ACCURACY,
                FixResult.NO_ACCURACY, FixResult.OVER_20M)) {
                assertEquals(Failure.TIMEOUT_INACCURATE, timeoutReason(invalid + age + accuracy))
                assertEquals(Failure.TIMEOUT_INACCURATE, timeoutReason(setOf(accuracy, age) + invalid))
            }
        }
    }

    @Test fun permissionChangesAndExceptions() {
        var permission = "fine"
        var failure: Any? = null
        fun check(action: () -> Unit) = withLocationAccess({ permission }, { failure = it }, action)
        check { permission = "coarse" }
        assertNull(failure)
        check { fail() }
        assertEquals("coarse", failure)
        for (next in listOf("coarse", "fine", "blocked", "denied")) {
            permission = "fine"
            failure = null
            check { permission = next; throw SecurityException() }
            assertEquals(if (next == "coarse") "coarse" else "denied", failure)
        }
        permission = "fine"
        check { throw IllegalStateException() }
        assertEquals(Failure.PROVIDER_ERROR, failure)
    }

    @Test fun anonymousDebugOnly() {
        var formatted = false
        diagnostic { formatted = true; "cache=empty" }
        assertEquals(BuildConfig.FLAVOR == "development" && BuildConfig.BUILD_TYPE == "debug", formatted)
        assertEquals("fix_src=update fix_provider=other fix_result=accepted acc_bucket=le_10m age_bucket=le_5s",
            fixSummary(false, "secret lat=35.0", FixResult.ACCEPTED, 7.35f, 1_234_567_890))
        assertEquals("fix_src=known fix_provider=gps fix_result=null acc_bucket=none age_bucket=invalid",
            fixSummary(true, "gps", null, null, null))
        diagnostic { throw IllegalStateException("secret") }
    }
}
