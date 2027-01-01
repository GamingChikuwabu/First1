package com.example.first1

internal inline fun diagnostic(message: () -> String) {
    if (!(BuildConfig.DEBUG && BuildConfig.BUILD_TYPE == "debug" && BuildConfig.FLAVOR == "development")) return
    try {
        android.util.Log.d("First1Debug", message())
    } catch (_: Exception) {
        // ログ失敗で測位やキャッシュ操作を中断させない。
    }
}

internal fun fixSummary(known: Boolean, provider: String?, result: FixResult?, accuracy: Float?, age: Long?): String {
    val source = if (known) "known" else "update"
    val safeProvider = when (provider) {
        "gps", "network" -> provider
        else -> "other"
    }
    val bucket = when {
        accuracy == null -> "none"
        !accuracy.isFinite() -> "invalid"
        accuracy <= 0f -> "zero_or_neg"
        accuracy <= 5f -> "le_5m"
        accuracy <= 10f -> "le_10m"
        accuracy <= 20f -> "le_20m"
        else -> "over_20m"
    }
    val freshness = when {
        age == null -> "invalid"
        age < 0 -> "future"
        age <= 1_000_000_000L -> "le_1s"
        age <= 5_000_000_000L -> "le_5s"
        else -> "gt_5s"
    }
    return "fix_src=$source fix_provider=$safeProvider fix_result=${result?.name?.lowercase()} " +
        "acc_bucket=$bucket age_bucket=$freshness"
}
