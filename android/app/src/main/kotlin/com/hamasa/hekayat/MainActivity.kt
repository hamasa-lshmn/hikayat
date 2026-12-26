package com.hamasa.hekayat

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Hikayat albums travel as a single .hky file. When one arrives from WhatsApp
 * and the person taps it, Android hands us the file: we copy it into the cache
 * so Dart can read a real path, and the app imports it as a new album.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hikayat/intent"
    private var channel: MethodChannel? = null
    private var pendingPath: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getIncomingFile" -> {
                    result.success(pendingPath)
                    pendingPath = null
                }
                else -> result.notImplemented()
            }
        }
        pendingPath = copyIncoming(intent)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingPath = copyIncoming(intent) ?: pendingPath
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val path = copyIncoming(intent)
        if (path != null) {
            pendingPath = path
            channel?.invokeMethod("incomingFile", path)
        }
    }

    private fun copyIncoming(intent: Intent?): String? {
        if (intent == null) return null
        val action = intent.action
        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND) return null
        val uri: Uri? = intent.data
            ?: @Suppress("DEPRECATION")
            (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
        if (uri == null) return null
        return try {
            val out = File(cacheDir, "incoming-${System.currentTimeMillis()}.hky")
            contentResolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            }
            if (out.length() > 0) out.absolutePath else null
        } catch (e: Exception) {
            null
        }
    }
}
