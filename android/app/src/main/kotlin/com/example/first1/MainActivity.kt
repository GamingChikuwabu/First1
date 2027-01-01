package com.example.first1

import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val manager by lazy { getSystemService(Context.LOCATION_SERVICE) as LocationManager }
    private val handler = Handler(Looper.getMainLooper())
    private val prefs by lazy { getSharedPreferences("device", MODE_PRIVATE) }
    private var pendingPermission: MethodChannel.Result? = null
    private var active: Attempt? = null
    private var foreground = false
    private val cacheExecutor = Executors.newSingleThreadExecutor()
    private var attached = false
    private var channel: MethodChannel? = null

    private fun cacheIO(result: MethodChannel.Result, fallback: Any, operation: (StoreCacheFile) -> Any) {
        cacheExecutor.execute {
            val response = try {
                operation(StoreCacheFile(noBackupFilesDir.toPath().resolve("store_cache")))
            } catch (_: Exception) {
                fallback
            }
            diagnostic {
                val status = if (response is Map<*, *>) response["status"] else response
                when (status) {
                    "ok", "empty", "corrupt", "saved", "deleted", "invalid", "ioError" -> "cache=$status"
                    else -> "cache=invalid"
                }
            }
            handler.post { if (attached) result.success(response) }
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).edit()
            .remove("flutter.maxSeenUtc").remove("maxSeenUtc").apply()
        attached = true
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "first1/device")
        channel?.setMethodCallHandler { call, result ->
            if (!attached) return@setMethodCallHandler
            val args = call.arguments as? Map<*, *>
            val generation = when (val value = args?.get("generation")) {
                is Long -> value
                is Int -> value.toLong()
                else -> 0L
            }
            when (call.method) {
                "readStoreCache" -> cacheIO(result, StoreCacheFile.corrupt) { it.read() }
                "writeStoreCache" -> cacheIO(result, "ioError") { it.write(args?.get("payload") as? String) }
                "deleteStoreCache" -> cacheIO(result, "ioError") { it.delete() }
                "permission" -> result.success(permission())
                "requestPermission" -> {
                    if (!foreground || pendingPermission != null || permission() == "fine") result.success(permission())
                    else {
                        pendingPermission = result
                        requestPermissions(arrayOf(ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION), 41)
                    }
                }
                "serviceEnabled" -> result.success(serviceEnabled())
                "openSettings" -> {
                    val intent = when (args?.get("target")) {
                        "location" -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                        "app" -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + packageName))
                        else -> null
                    }
                    result.success(intent != null && launch(intent) == "opened")
                }
                "openUrl" -> {
                    val url = args?.get("url") as? String
                    result.success(if (url != null && canonicalLink(url)) launch(Intent(Intent.ACTION_VIEW, Uri.parse(url))) else "invalid")
                }
                "locate" -> {
                    active?.finish("cancelled")
                    if (!foreground || generation <= 0) result.success("cancelled")
                    else Attempt(generation, result).also { active = it; it.start() }
                }
                "cancel" -> {
                    if (active?.generation == generation) active?.finish("cancelled")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun permission(): String = when {
        checkSelfPermission(ACCESS_FINE_LOCATION) == PERMISSION_GRANTED -> "fine"
        checkSelfPermission(ACCESS_COARSE_LOCATION) == PERMISSION_GRANTED -> "coarse"
        prefs.getBoolean("asked", false) && !shouldShowRequestPermissionRationale(ACCESS_FINE_LOCATION) -> "blocked"
        else -> "denied"
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == 41) {
            if (grants.isNotEmpty()) prefs.edit().putBoolean("asked", true).apply()
            pendingPermission?.success(permission())
            pendingPermission = null
        }
    }

    private fun serviceEnabled(): Boolean = if (Build.VERSION.SDK_INT >= 28) manager.isLocationEnabled
        else Settings.Secure.getInt(contentResolver, Settings.Secure.LOCATION_MODE, 0) != 0

    private fun launch(intent: Intent): String = try {
        startActivity(intent)
        "opened"
    } catch (_: ActivityNotFoundException) { "noHandler" }
      catch (_: SecurityException) { "blocked" }

    private fun canonicalLink(url: String): Boolean {
        if (Regex("https://www\\.instagram\\.com/(p|reel)/[A-Za-z0-9_-]+/").matches(url)) return true
        val match = Regex("https://www\\.google\\.com/maps/search/\\?api=1&query=([^&]+)&query_place_id=([^&]+)").matchEntire(url) ?: return false
        return match.groupValues.drop(1).all {
            val decoded = Uri.decode(it)
            decoded.isNotBlank() && Uri.encode(decoded) == it
        }
    }

    override fun onStart() { super.onStart(); foreground = true }
    override fun onStop() { foreground = false; active?.finish("cancelled"); super.onStop() }
    private fun detach() {
        attached = false
        channel?.setMethodCallHandler(null)
        channel = null
        cacheExecutor.shutdown()
        active?.finish("cancelled")
        pendingPermission = null
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        detach()
        super.cleanUpFlutterEngine(engine)
    }

    override fun onDestroy() {
        detach()
        super.onDestroy()
    }

    @Suppress("MissingPermission", "DEPRECATION")
    private inner class Attempt(val generation: Long, private val result: MethodChannel.Result) : LocationListener {
        private val started = SystemClock.elapsedRealtimeNanos()
        private val rejected = mutableSetOf<FixResult>()
        private val deadline = started + 3_000_000_000L
        private lateinit var providers: List<String>
        private val timeout = Runnable { checkState(expired = true) }

        fun start() {
            withLocationAccess(::permission, ::finish) {
                if (!serviceEnabled()) { finish("off"); return }
                providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
                    .filter { it in manager.allProviders && manager.isProviderEnabled(it) }
                diagnostic { "gen=$generation providers=${providers.joinToString("+").ifEmpty { "none" }}" }
                if (providers.isEmpty()) { finish(Failure.NO_PROVIDER); return }
                val known = providers.map { provider ->
                    val fix = manager.getLastKnownLocation(provider)
                    if (fix == null) diagnostic { "gen=$generation " + fixSummary(true, provider, null, null, null) }
                    fix
                }
                val best = known.filterNotNull().filter { suitable(it, known = true) }.sortedWith(
                    compareByDescending<Location> { it.elapsedRealtimeNanos }.thenBy { it.accuracy }
                ).firstOrNull()
                if (!checkState()) return
                if (BuildConfig.FLAVOR == "acceptance") {
                    val category = when {
                        best != null -> "suitable"
                        known.all { it == null } -> "all-null"
                        else -> "unsuitable"
                    }
                    android.util.Log.i("First1Timing", "known-fix=" + category)
                }
                // プロバイダの再確認中にも既知位置の鮮度期限を越え得る。
                if (best != null && SystemClock.elapsedRealtimeNanos() - best.elapsedRealtimeNanos <= 5_000_000_000L) {
                    accept(best)
                    return
                }
                if (best != null) rejected.add(FixResult.STALE)
                providers.forEach { manager.requestLocationUpdates(it, 0L, 0f, this, Looper.getMainLooper()) }
                handler.postDelayed(timeout, ((deadline-SystemClock.elapsedRealtimeNanos()+999999)/1000000).coerceAtLeast(0))
            }
        }

        private fun suitable(fix: Location, known: Boolean): Boolean {
            val accuracy = if (fix.hasAccuracy()) fix.accuracy else null
            val age = try {
                Math.subtractExact(SystemClock.elapsedRealtimeNanos(), fix.elapsedRealtimeNanos)
            } catch (_: ArithmeticException) { null }
            val result = classify(fix.latitude, fix.longitude, accuracy, age)
            if (result != FixResult.ACCEPTED) rejected.add(result)
            diagnostic { "gen=$generation " + fixSummary(known, fix.provider, result, accuracy, age) }
            return result == FixResult.ACCEPTED
        }

        private fun checkState(expired: Boolean = false, disabled: Boolean = false): Boolean {
            if (active !== this) return false
            withLocationAccess(::permission, ::finish) {
                when {
                    disabled || providers.any { !manager.isProviderEnabled(it) } -> finish(Failure.PROVIDER_DISABLED)
                    expired || SystemClock.elapsedRealtimeNanos() >= deadline -> finish(timeoutReason(rejected))
                }
            }
            return active === this
        }

        private fun accept(fix: Location) {
            finish(mapOf("lat" to fix.latitude, "lon" to fix.longitude,
                "accuracyM" to fix.accuracy.toDouble(), "elapsedRealtimeNanos" to fix.elapsedRealtimeNanos))
        }

        override fun onLocationChanged(fix: Location) {
            if (checkState() && suitable(fix, known = false)) accept(fix)
        }

        override fun onProviderDisabled(provider: String) {
            if (provider in providers) checkState(disabled = true)
        }
        override fun onProviderEnabled(provider: String) {}
        @Deprecated("Deprecated in Android") override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

        fun finish(value: Any) {
            if (active !== this) return
            active = null
            handler.removeCallbacks(timeout)
            if (BuildConfig.FLAVOR == "acceptance") {
                val elapsedMs = (SystemClock.elapsedRealtimeNanos() - deadline + 3_000_000_000L) / 1_000_000
                android.util.Log.i("First1Timing", "locate_ms=" + elapsedMs)
            }
            try { manager.removeUpdates(this) } catch (_: RuntimeException) {}
            diagnostic {
                val reason = when (value) {
                    is Failure -> " reason=${value.name.lowercase()}"
                    "cancelled", "coarse", "denied", "off" -> " reason=$value"
                    else -> ""
                }
                "gen=$generation elapsed_ms=${(SystemClock.elapsedRealtimeNanos() - started) / 1_000_000}$reason"
            }
            if (attached) result.success(if (value is Failure) value.response() else value)
        }
    }
}
