package com.mohammedemad333.avenelle

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.os.Build
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.io.IOException

/** The files the 3D page may load. Nothing else is answered, and nothing goes to the network. */
object Avatar3DFiles {
    const val ORIGIN = "https://appassets.androidplatform.net"
    const val FOLDER = "avatar3d"
    const val MODEL = "avenelle.glb"
    private val types = mapOf(
        "index.html" to "text/html",
        "avatar3d.js" to "text/javascript",
        MODEL to "model/gltf-binary",
    )

    /** The packaged file name and its type, or null when the address is not one of ours. */
    fun lookup(scheme: String?, host: String?, path: String?): Pair<String, String>? {
        if ("$scheme://$host" != ORIGIN) return null
        val name = path?.removePrefix("/$FOLDER/") ?: return null
        if (path != "/$FOLDER/$name") return null
        return types[name]?.let { name to it }
    }
}

/**
 * Shows the 3D Avenelle in a WebView that reads only packaged files. The model
 * is private art and is not in the public repository, so a build can lack it.
 */
class Avatar3DBridge(private val context: Context, engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "avenelle/avatar3d")

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "available") result.success(available()) else result.notImplemented()
        }
        val messenger = engine.dartExecutor.binaryMessenger
        engine.platformViewsController.registry.registerViewFactory(
            "avenelle/avatar3d",
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, id: Int, args: Any?): PlatformView =
                    Avatar3DView(context, id, messenger)
            },
        )
    }

    private fun available(): Boolean {
        val packaged = context.assets.list(Avatar3DFiles.FOLDER)?.contains(Avatar3DFiles.MODEL) == true
        val browser = Build.VERSION.SDK_INT < Build.VERSION_CODES.O || WebView.getCurrentWebViewPackage() != null
        return packaged && browser
    }

    fun close() = channel.setMethodCallHandler(null)
}

@SuppressLint("SetJavaScriptEnabled")
private class Avatar3DView(context: Context, id: Int, messenger: BinaryMessenger) : PlatformView {
    private val channel = MethodChannel(messenger, "avenelle/avatar3d/$id")
    private val web = WebView(context)
    private var disposed = false

    init {
        web.setBackgroundColor(Color.TRANSPARENT)
        web.isVerticalScrollBarEnabled = false
        web.isHorizontalScrollBarEnabled = false
        web.isFocusable = false
        web.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        web.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) safeBrowsingEnabled = false
        }
        web.addJavascriptInterface(Host(), "AvenelleHost")
        web.webViewClient = Client(context)
        channel.setMethodCallHandler { call, result ->
            val state = call.arguments as? String
            if (call.method == "set" && state != null) {
                web.evaluateJavascript("window.avenelle?.set($state)", null)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        // The Avenelle Test app shows the frame rate; the real app does not.
        val fps = if (context.packageName.endsWith(".test")) "#fps" else ""
        web.loadUrl("${Avatar3DFiles.ORIGIN}/${Avatar3DFiles.FOLDER}/index.html$fps")
    }

    override fun getView(): View = web

    override fun dispose() {
        if (disposed) return
        disposed = true
        channel.setMethodCallHandler(null)
        web.destroy()
    }

    private fun report(state: String) {
        if (!disposed) channel.invokeMethod("state", state)
    }

    private inner class Host {
        // WebView calls this on its own thread.
        @JavascriptInterface
        fun state(value: String) {
            web.post { report(value) }
        }
    }

    private inner class Client(private val context: Context) : WebViewClient() {
        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
            val url = request.url
            val file = Avatar3DFiles.lookup(url.scheme, url.host, url.path) ?: return missing()
            return try {
                val stream = context.assets.open("${Avatar3DFiles.FOLDER}/${file.first}")
                WebResourceResponse(file.second, if (file.second.startsWith("text/")) "utf-8" else null, stream)
            } catch (_: IOException) {
                missing()
            }
        }

        private fun missing() =
            WebResourceResponse("text/plain", "utf-8", 404, "Not Found", emptyMap(), ByteArrayInputStream(ByteArray(0)))

        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true

        // Without this the whole app would close when the page's process dies.
        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            report("failed")
            return true
        }
    }
}
