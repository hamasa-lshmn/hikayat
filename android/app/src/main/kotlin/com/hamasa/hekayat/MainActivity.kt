package com.hamasa.hekayat

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Hikayat albums travel as a single .hky file. When one arrives from WhatsApp
 * and the person taps it, Android hands us the file: we copy it into the cache
 * off the UI thread so Dart can read a real path, and the app imports it once.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hikayat/intent"
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var channel: MethodChannel? = null
    private var pendingPath: String? = null
    private var dartReady: Boolean = false
    private var launchIntentHandled: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getIncomingFile" -> {
                    dartReady = true
                    val path = pendingPath
                    pendingPath = null
                    result.success(path)
                }
                else -> result.notImplemented()
            }
        }
        ioExecutor.execute { pruneOldIncomingFiles() }
        if (!launchIntentHandled) {
            launchIntentHandled = true
            handleIncomingIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun handleIncomingIntent(intent: Intent?) {
        val uri = extractIncomingUri(intent) ?: return
        ioExecutor.execute {
            val copiedPath = copyUriToCache(uri) ?: return@execute
            mainHandler.post {
                if (isDestroyed || isFinishing) return@post
                if (dartReady && channel != null) {
                    channel?.invokeMethod("incomingFile", copiedPath)
                } else {
                    pendingPath = copiedPath
                }
            }
        }
    }

    private fun extractIncomingUri(intent: Intent?): Uri? {
        if (intent == null) return null
        val action = intent.action
        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND) return null
        intent.data?.let { return it }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        }
    }

    private fun copyUriToCache(uri: Uri): String? {
        val out = File(cacheDir, "incoming-${System.currentTimeMillis()}.hky")
        return try {
            contentResolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            }
            if (out.exists() && out.length() > 0) {
                out.absolutePath
            } else {
                out.delete()
                null
            }
        } catch (_: Exception) {
            out.delete()
            null
        }
    }

    private fun pruneOldIncomingFiles() {
        val cutoff = System.currentTimeMillis() - 60L * 60L * 1000L // 1 hour
        try {
            cacheDir.listFiles()?.forEach { file ->
                if (file.name.startsWith("incoming-") &&
                    file.name.endsWith(".hky") &&
                    file.lastModified() < cutoff
                ) {
                    file.delete()
                }
            }
        } catch (_: Exception) {
            // Best-effort cache cleanup.
        }
    }
}
