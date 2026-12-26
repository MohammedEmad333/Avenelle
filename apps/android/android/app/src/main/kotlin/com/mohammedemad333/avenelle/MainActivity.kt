package com.mohammedemad333.avenelle

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var voice: VoiceBridge? = null
    private var actions: ActionBridge? = null
    private var actionStorage: MemoryBridge? = null
    private var memory: MemoryBridge? = null
    private var deviceSession: MemoryBridge? = null
    private var preferences: MemoryBridge? = null
    private var avatar3d: Avatar3DBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        voice = VoiceBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        memory = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        actions = ActionBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        actionStorage = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger, "action-store")
        // The remembered sign-in, encrypted with an Android Keystore key.
        deviceSession = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger, "device-session")
        preferences = MemoryBridge(this, flutterEngine.dartExecutor.binaryMessenger, "preferences")
        avatar3d = Avatar3DBridge(this, flutterEngine)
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
        deviceSession?.close()
        deviceSession = null
        preferences?.close()
        preferences = null
        avatar3d?.close()
        avatar3d = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
