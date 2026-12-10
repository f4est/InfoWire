package com.infowire.infowire

import android.app.assist.AssistContent
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val securityChannel = "com.infowire/security"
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
