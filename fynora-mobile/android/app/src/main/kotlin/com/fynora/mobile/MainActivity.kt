package com.fynora.mobile

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareTextToX" -> shareTextToX(
                        call.argument<String>("text").orEmpty(),
                        result,
                    )
                    "shareTextToInstagram" -> shareTextToInstagram(
                        call.argument<String>("text").orEmpty(),
                        result,
                    )
                    "shareImageToX" -> shareImageToX(
                        call.argument<String>("imageUrl").orEmpty(),
                        call.argument<String>("text").orEmpty(),
                        call.argument<String>("apiKey").orEmpty(),
                        result,
                    )
                    "shareImageToInstagram" -> shareImageToInstagram(
                        call.argument<String>("imageUrl").orEmpty(),
                        call.argument<String>("caption").orEmpty(),
                        call.argument<String>("apiKey").orEmpty(),
                        result,
                    )
                    "openInstagram" -> openInstagram(result)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun shareTextToX(text: String, result: MethodChannel.Result) {
        if (text.isBlank()) {
            result.error("INVALID_ARGUMENT", "There is no text to share.", null)
            return
        }

        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            setPackage(X_PACKAGE)
        }

        if (intent.resolveActivity(packageManager) != null) {
            try {
                startActivity(intent)
                result.success(null)
            } catch (error: Exception) {
                result.error("SHARE_FAILED", "Could not open X: ${error.message}", null)
            }
            return
        }

        try {
            val encoded = URLEncoder.encode(text, "UTF-8")
            val browserIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("https://x.com/intent/tweet?text=$encoded"),
            )
            startActivity(browserIntent)
            result.success(null)
        } catch (error: Exception) {
            result.error("SHARE_FAILED", "Could not open X: ${error.message}", null)
        }
    }

    private fun shareTextToInstagram(text: String, result: MethodChannel.Result) {
        if (text.isBlank()) {
            result.error("INVALID_ARGUMENT", "There is no caption to share.", null)
            return
        }
        copyToClipboard(text)
        openInstagram(result)
    }

    private fun shareImageToX(
        imageUrl: String,
        caption: String,
        apiKey: String,
        result: MethodChannel.Result,
    ) {
        if (imageUrl.isBlank()) {
            result.error("INVALID_ARGUMENT", "Image URL is missing.", null)
            return
        }

        executor.execute {
            try {
                val uri = downloadToShareCache(imageUrl, apiKey)
                mainHandler.post {
                    if (isFinishing || isDestroyed) {
                        result.error("SHARE_CANCELLED", "The screen closed before sharing.", null)
                        return@post
                    }
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "image/png"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = ClipData.newRawUri("shared image", uri)
                        if (caption.isNotBlank()) {
                            putExtra(Intent.EXTRA_TEXT, caption)
                        }
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        setPackage(X_PACKAGE)
                    }
                    if (intent.resolveActivity(packageManager) == null) {
                        result.error(
                            "APP_NOT_FOUND",
                            "X is not installed. Install the X app to share images with a caption.",
                            null,
                        )
                        return@post
                    }
                    try {
                        startActivity(intent)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("SHARE_FAILED", "Could not open X: ${error.message}", null)
                    }
                }
            } catch (error: Exception) {
                mainHandler.post {
                    result.error(
                        "DOWNLOAD_FAILED",
                        "Could not download the image: ${error.message}",
                        null,
                    )
                }
            }
        }
    }

    private fun shareImageToInstagram(
        imageUrl: String,
        caption: String,
        apiKey: String,
        result: MethodChannel.Result,
    ) {
        if (imageUrl.isBlank()) {
            result.error("INVALID_ARGUMENT", "Image URL is missing.", null)
            return
        }

        executor.execute {
            try {
                val uri = downloadToShareCache(imageUrl, apiKey)
                mainHandler.post {
                    if (isFinishing || isDestroyed) {
                        result.error("SHARE_CANCELLED", "The screen closed before sharing.", null)
                        return@post
                    }
                    if (caption.isNotBlank()) {
                        copyToClipboard(caption)
                    }
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "image/png"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = ClipData.newRawUri("shared image", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        setPackage(INSTAGRAM_PACKAGE)
                    }
                    if (intent.resolveActivity(packageManager) == null) {
                        result.error(
                            "APP_NOT_FOUND",
                            "Instagram is not installed. The caption was copied to the clipboard.",
                            null,
                        )
                        return@post
                    }
                    try {
                        startActivity(intent)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error(
                            "SHARE_FAILED",
                            "Could not open Instagram: ${error.message}",
                            null,
                        )
                    }
                }
            } catch (error: Exception) {
                mainHandler.post {
                    result.error(
                        "DOWNLOAD_FAILED",
                        "Could not download the image: ${error.message}",
                        null,
                    )
                }
            }
        }
    }

    private fun openInstagram(result: MethodChannel.Result) {
        val intent = packageManager.getLaunchIntentForPackage(INSTAGRAM_PACKAGE)
        if (intent == null) {
            result.error("APP_NOT_FOUND", "Instagram is not installed.", null)
            return
        }
        try {
            startActivity(intent)
            result.success(null)
        } catch (error: Exception) {
            result.error("SHARE_FAILED", "Could not open Instagram: ${error.message}", null)
        }
    }

    private fun copyToClipboard(text: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(ClipData.newPlainText("Fynora caption", text))
    }

    private fun downloadToShareCache(imageUrl: String, apiKey: String): Uri {
        val parsed = URL(imageUrl)
        if (parsed.protocol != "http" && parsed.protocol != "https") {
            throw IllegalArgumentException("Unsupported image URL.")
        }

        val shareDir = File(cacheDir, "shared").apply { mkdirs() }
        val cutoff = System.currentTimeMillis() - SHARE_CACHE_MAX_AGE_MS
        shareDir.listFiles()?.forEach { file ->
            if (file.lastModified() < cutoff) {
                file.delete()
            }
        }

        val connection = parsed.openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10_000
            connection.readTimeout = 30_000
            connection.instanceFollowRedirects = true
            connection.setRequestProperty("Accept", "image/*")
            if (apiKey.isNotBlank()) {
                connection.setRequestProperty("x-api-key", apiKey)
            }

            val responseCode = connection.responseCode
            if (responseCode !in 200..299) {
                throw IllegalStateException("server returned HTTP $responseCode")
            }

            val file = File(shareDir, "share-${System.currentTimeMillis()}.png")
            val total = connection.inputStream.use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(8192)
                    var totalBytes = 0L
                    while (true) {
                        val read = input.read(buffer)
                        if (read == -1) {
                            break
                        }
                        totalBytes += read
                        if (totalBytes > MAX_IMAGE_BYTES) {
                            throw IllegalStateException("image is larger than 20 MB")
                        }
                        output.write(buffer, 0, read)
                    }
                    totalBytes
                }
            }
            if (total == 0L) {
                file.delete()
                throw IllegalStateException("image is empty")
            }
            return FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        private const val SHARE_CHANNEL = "com.fynora.mobile/share"
        private const val X_PACKAGE = "com.twitter.android"
        private const val INSTAGRAM_PACKAGE = "com.instagram.android"
        private const val MAX_IMAGE_BYTES = 20L * 1024 * 1024
        private const val SHARE_CACHE_MAX_AGE_MS = 24L * 60 * 60 * 1000
    }
}
