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
        private val deadline = SystemClock.elapsedRealtimeNanos() + 3_000_000_000L
        private lateinit var providers: List<String>
        private val timeout = Runnable { checkState("timeout") }

        fun start() {
            try {
                if (permission() != "fine") { finish(if (permission()=="coarse") "coarse" else "denied"); return }
                if (!serviceEnabled()) { finish("off"); return }
                providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
                    .filter { it in manager.allProviders && manager.isProviderEnabled(it) }
                if (providers.isEmpty()) { finish("unavailable"); return }
                val known = providers.map { manager.getLastKnownLocation(it) }
                val best = known.filterNotNull().filter(::suitable).sortedWith(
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
                if (best != null) { onLocationChanged(best); return }
                providers.forEach { manager.requestLocationUpdates(it, 0L, 0f, this, Looper.getMainLooper()) }
                handler.postDelayed(timeout, ((deadline-SystemClock.elapsedRealtimeNanos()+999999)/1000000).coerceAtLeast(0))
            } catch (_: SecurityException) { finish("denied") }
              catch (_: RuntimeException) { finish("unavailable") }
        }

        private fun suitable(fix: Location): Boolean = fix.hasAccuracy() && fix.accuracy > 0f && fix.accuracy <= 20f &&
            fix.latitude in -90.0..90.0 && fix.longitude in -180.0..180.0 &&
            SystemClock.elapsedRealtimeNanos() - fix.elapsedRealtimeNanos in 0L..5_000_000_000L

        private fun checkState(fallback: String? = null): Boolean {
            if (active !== this) return false
            val failure = try {
                when {
                    permission() != "fine" -> "denied"
                    providers.any { !manager.isProviderEnabled(it) } -> "unavailable"
                    SystemClock.elapsedRealtimeNanos() >= deadline -> "timeout"
                    else -> fallback
                }
            } catch (_: SecurityException) { "denied" }
              catch (_: RuntimeException) { "unavailable" }
            if (failure != null) finish(failure)
            return failure == null
        }

        override fun onLocationChanged(fix: Location) {
            if (checkState() && suitable(fix)) finish(mapOf("lat" to fix.latitude, "lon" to fix.longitude,
                "accuracyM" to fix.accuracy.toDouble(), "elapsedRealtimeNanos" to fix.elapsedRealtimeNanos))
        }
        override fun onProviderDisabled(provider: String) { if (provider in providers) finish("unavailable") }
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
            if (attached) result.success(value)
        }
    }
}
