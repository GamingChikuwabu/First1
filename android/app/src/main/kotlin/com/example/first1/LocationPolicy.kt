package com.example.first1

internal const val LOCATE_TIMEOUT_NANOS = 30_000_000_000L

internal enum class Failure(val status: String = "unavailable") {
    NO_PROVIDER, PROVIDER_DISABLED, PROVIDER_ERROR,
    TIMEOUT_NO_FIX("timeout"), TIMEOUT_INACCURATE("timeout"), TIMEOUT_STALE("timeout"),
    INVALID_RESPONSE;

    fun response() = mapOf("status" to status, "reason" to name.lowercase())
}

internal enum class FixResult {
    ACCEPTED, INVALID_COORD, NO_ACCURACY, INVALID_ACCURACY, ZERO_ACCURACY, OVER_20M, FUTURE, STALE
}

internal fun classify(lat: Double, lon: Double, accuracy: Float?, age: Long?): FixResult = when {
    !lat.isFinite() || !lon.isFinite() || lat !in -90.0..90.0 || lon !in -180.0..180.0 ->
        FixResult.INVALID_COORD
    accuracy == null -> FixResult.NO_ACCURACY
    !accuracy.isFinite() -> FixResult.INVALID_ACCURACY
    accuracy <= 0f -> FixResult.ZERO_ACCURACY
    accuracy > 20f -> FixResult.OVER_20M
    age != null && age < 0 -> FixResult.FUTURE
    age == null || age > 5_000_000_000L -> FixResult.STALE
    else -> FixResult.ACCEPTED
}

internal fun timeoutReason(results: Set<FixResult>): Failure = when {
    results.any { it == FixResult.NO_ACCURACY || it == FixResult.INVALID_ACCURACY ||
        it == FixResult.ZERO_ACCURACY || it == FixResult.OVER_20M } -> Failure.TIMEOUT_INACCURATE
    FixResult.STALE in results || FixResult.FUTURE in results -> Failure.TIMEOUT_STALE
    FixResult.INVALID_COORD in results -> Failure.INVALID_RESPONSE
    else -> Failure.TIMEOUT_NO_FIX
}

internal fun permissionFailure(permission: String) = when (permission) {
    "fine" -> null
    "coarse" -> "coarse"
    else -> "denied"
}

internal inline fun withLocationAccess(permission: () -> String, fail: (Any) -> Unit, action: () -> Unit) {
    try {
        val failure = permissionFailure(permission())
        if (failure != null) fail(failure) else action()
    } catch (_: SecurityException) {
        val coarse = try { permission() == "coarse" } catch (_: RuntimeException) { false }
        fail(if (coarse) "coarse" else "denied")
    } catch (_: RuntimeException) {
        fail(Failure.PROVIDER_ERROR)
    }
}
