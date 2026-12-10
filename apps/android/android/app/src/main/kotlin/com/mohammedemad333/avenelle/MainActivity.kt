package com.mohammedemad333.avenelle

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var voice: VoiceBridge? = null
    private var actions: ActionBridge? = null
    private var actionStorage: MemoryBridge? = null
    private var memory: MemoryBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        voice = VoiceBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        memory = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        actions = ActionBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        actionStorage = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger, "action-store")
    }

    override fun onResume() {
        super.onResume()
        voice?.foreground = true
        actions?.foreground = true
    }

    override fun onPause() {
        voice?.suspendAudio()
        actions?.foreground = false
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        voice?.permissionResult(requestCode, results)
        actions?.permissionResult(requestCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        voice?.close()
        voice = null
        actions?.close()
        actions = null
        actionStorage?.close()
        actionStorage = null
        memory?.close()
        memory = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
