package com.mohammedemad333.avenelle

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var voice: VoiceBridge? = null
    private var memory: MemoryBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        voice = VoiceBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        memory = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onResume() {
        super.onResume()
        voice?.foreground = true
    }

    override fun onPause() {
        voice?.suspendAudio()
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        voice?.permissionResult(requestCode, results)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        voice?.close()
        voice = null
        memory?.close()
        memory = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
