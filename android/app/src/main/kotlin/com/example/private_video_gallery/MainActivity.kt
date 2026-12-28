package com.example.private_video_gallery

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Blocks screenshots and hides the content in the recent apps list.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
