package com.infowire.infowire

import android.app.DownloadManager
import android.app.assist.AssistContent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.os.Environment
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val securityChannel = "com.infowire/security"
    private val updaterChannel = "com.infowire/updater"
    private var screenProtected = true

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Secure by default until an authorized user with exemption logs in
        applyScreenProtection(true)
    }

    override fun onResume() {
        super.onResume()
        applyScreenProtection(screenProtected)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applyScreenProtection(screenProtected)
        }
    }

    override fun onProvideAssistData(outData: Bundle?) {
        if (screenProtected) {
            outData?.clear()
            return
        }
        super.onProvideAssistData(outData)
    }

    override fun onProvideAssistContent(outContent: AssistContent?) {
        if (screenProtected && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            outContent?.clipData = null
            outContent?.structuredData = null
            return
        }
        super.onProvideAssistContent(outContent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkEnvironment" -> {
                        result.success(
                            mapOf(
                                "isDebuggerConnected" to (Debug.isDebuggerConnected() || hasTracerPid()),
                                "isRooted" to hasRootIndicators(),
                                "isEmulator" to isEmulatorNative(),
                            )
                        )
                    }
                    "setSecurityProtection" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        screenProtected = enabled
                        runOnUiThread {
                            applyScreenProtection(enabled)
                            result.success(true)
                        }
                    }
                    "openExternalUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enqueueUpdate" -> {
                        val url = call.argument<String>("url") ?: ""
                        val version = call.argument<String>("version") ?: ""
                        if (url.isEmpty() || version.isEmpty()) {
                            result.success(mapOf("status" to "failed", "progress" to 0.0))
                            return@setMethodCallHandler
                        }
                        result.success(enqueueBackgroundApk(url, version))
                    }
                    "getUpdateStatus" -> {
                        val version = call.argument<String>("version") ?: ""
                        if (version.isEmpty()) {
                            result.success(mapOf("status" to "idle", "progress" to 0.0))
                            return@setMethodCallHandler
                        }
                        result.success(queryBackgroundApkStatus(version))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun safeApkFileName(version: String): String {
        val clean = version.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        return "infowire_v$clean.apk"
    }

    private fun enqueueBackgroundApk(url: String, version: String): Map<String, Any> {
        val downloadsDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
        val fileName = safeApkFileName(version)
        val targetFile = if (downloadsDir != null) File(downloadsDir, fileName) else null

        val currentStatus = queryBackgroundApkStatus(version)
        val st = currentStatus["status"] as? String ?: "idle"
        if (st == "completed" || st == "running") {
            return currentStatus
        }

        // Remove older partial/previous APKs so storage stays clean
        downloadsDir?.listFiles()?.forEach { f ->
            if (f.name.startsWith("infowire_v") && f.name.endsWith(".apk") && f.name != fileName) {
                try {
                    f.delete()
                } catch (_: Throwable) {
                }
            }
        }
        if (targetFile != null && targetFile.exists()) {
            try {
                targetFile.delete()
            } catch (_: Throwable) {
            }
        }

        return try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val req = DownloadManager.Request(Uri.parse(url)).apply {
                setTitle("Обновление InfoWire v$version")
                setDescription("Скачивание в фоновом режиме...")
                setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                setMimeType("application/vnd.android.package-archive")
                setDestinationInExternalFilesDir(this@MainActivity, Environment.DIRECTORY_DOWNLOADS, fileName)
                setAllowedOverMetered(true)
                setAllowedOverRoaming(true)
                addRequestHeader("User-Agent", "InfoWire-Android-Updater")
            }
            val downloadId = dm.enqueue(req)
            getSharedPreferences("infowire_updater", Context.MODE_PRIVATE)
                .edit()
                .putLong("download_id_$version", downloadId)
                .apply()
            mapOf("status" to "running", "progress" to 0.0, "downloadId" to downloadId)
        } catch (_: Throwable) {
            mapOf("status" to "failed", "progress" to 0.0)
        }
    }

    private fun queryBackgroundApkStatus(version: String): Map<String, Any> {
        val downloadsDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
        val fileName = safeApkFileName(version)
        val targetFile = if (downloadsDir != null) File(downloadsDir, fileName) else null
        val prefs = getSharedPreferences("infowire_updater", Context.MODE_PRIVATE)
        val downloadId = prefs.getLong("download_id_$version", -1L)

        if (downloadId > 0) {
            try {
                val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                val query = DownloadManager.Query().setFilterById(downloadId)
                dm.query(query)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val statusIdx = cursor.getColumnIndex(DownloadManager.COLUMN_STATUS)
                        val bytesIdx = cursor.getColumnIndex(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                        val totalIdx = cursor.getColumnIndex(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
                        val status = if (statusIdx >= 0) cursor.getInt(statusIdx) else 0
                        val bytes = if (bytesIdx >= 0) cursor.getLong(bytesIdx) else 0L
                        val total = if (totalIdx >= 0) cursor.getLong(totalIdx) else 0L
                        val progress = if (total > 0) (bytes.toDouble() / total.toDouble()).coerceIn(0.0, 1.0) else 0.0

                        return when (status) {
                            DownloadManager.STATUS_SUCCESSFUL -> {
                                if (targetFile != null && targetFile.exists() && targetFile.length() > 1_000_000L) {
                                    mapOf("status" to "completed", "progress" to 1.0, "path" to targetFile.absolutePath)
                                } else {
                                    mapOf("status" to "failed", "progress" to 0.0)
                                }
                            }
                            DownloadManager.STATUS_RUNNING,
                            DownloadManager.STATUS_PENDING,
                            DownloadManager.STATUS_PAUSED -> {
                                mapOf("status" to "running", "progress" to progress, "downloadId" to downloadId)
                            }
                            DownloadManager.STATUS_FAILED -> {
                                mapOf("status" to "failed", "progress" to 0.0)
                            }
                            else -> mapOf("status" to "idle", "progress" to 0.0)
                        }
                    }
                }
            } catch (_: Throwable) {
            }
        }

        if (targetFile != null && targetFile.exists() && targetFile.length() > 1_000_000L) {
            return mapOf("status" to "completed", "progress" to 1.0, "path" to targetFile.absolutePath)
        }
        return mapOf("status" to "idle", "progress" to 0.0)
    }

    private fun applyScreenProtection(enabled: Boolean) {
        screenProtected = enabled
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                try {
                    window.setHideOverlayWindows(true)
                } catch (_: Throwable) {
                }
            }
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                try {
                    window.setHideOverlayWindows(false)
                } catch (_: Throwable) {
                }
            }
        }
    }

    private fun hasTracerPid(): Boolean {
        return try {
            val status = File("/proc/self/status").readText()
            val match = Regex("TracerPid:\\s*(\\d+)").find(status)
            val pid = match?.groupValues?.get(1)?.toIntOrNull() ?: 0
            pid > 0
        } catch (_: Throwable) {
            false
        }
    }

    private fun isEmulatorNative(): Boolean {
        val fp = Build.FINGERPRINT.lowercase()
        val model = Build.MODEL.lowercase()
        val brand = Build.BRAND.lowercase()
        val device = Build.DEVICE.lowercase()
        val product = Build.PRODUCT.lowercase()
        val hardware = Build.HARDWARE.lowercase()
        return fp.startsWith("generic") ||
            fp.startsWith("unknown") ||
            model.contains("google_sdk") ||
            model.contains("emulator") ||
            model.contains("android sdk built for x86") ||
            hardware.contains("goldfish") ||
            hardware.contains("ranchu") ||
            product.contains("sdk_gphone") ||
            product.contains("vbox86p") ||
            (brand.startsWith("generic") && device.startsWith("generic"))
    }

    private fun hasRootIndicators(): Boolean {
        val paths = arrayOf(
            "/system/app/Superuser.apk",
            "/sbin/su",
            "/system/bin/su",
            "/system/xbin/su",
            "/data/local/xbin/su",
            "/data/local/bin/su",
            "/system/sd/xbin/su",
            "/system/bin/failsafe/su",
            "/data/local/su",
            "/su/bin/su",
            "/data/adb/magisk",
            "/data/adb/ksu",
            "/data/adb/ap",
            "/data/adb/lspd",
            "/data/local/tmp/frida-server",
            "/data/local/tmp/re.frida.server"
        )
        for (p in paths) {
            if (File(p).exists()) return true
        }
        val tags = Build.TAGS
        if (tags != null && tags.contains("test-keys")) return true
        return false
    }
}
