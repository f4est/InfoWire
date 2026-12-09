package com.infowire.infowire

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Block screenshots, screen recording, and recent-apps preview
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
