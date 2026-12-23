package com.example.sakuskill

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val ATTACHMENT_CHANNEL = "com.example.sakuskill/attachments"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ATTACHMENT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val fileName = call.argument<String>("fileName") ?: "lampiran"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("INVALID_ARGS", "Isi file kosong.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val location = saveFileToDownloads(fileName, mimeType, bytes)
                            result.success(mapOf("saved" to true, "location" to location))
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message ?: "Gagal menyimpan file.", null)
                        }
                    }

                    "openFile" -> {
                        val fileName = call.argument<String>("fileName") ?: "lampiran"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) {
                            result.error("INVALID_ARGS", "Isi file kosong.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val opened = openWithExternalApp(fileName, mimeType, bytes)
                            result.success(mapOf("opened" to opened))
                        } catch (e: Exception) {
                            result.error("OPEN_FAILED", e.message ?: "Gagal membuka file.", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw.replace(Regex("""[^a-zA-Z0-9._-]"""), "_").trim('_')
        return if (cleaned.isEmpty()) "lampiran_sakuskill" else cleaned
    }

    private fun saveFileToDownloads(fileName: String, mimeType: String, bytes: ByteArray): String {
        val safeName = sanitizeFileName(fileName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/SakuSkill")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Tidak dapat membuat berkas di Download.")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: throw IllegalStateException("Gagal menulis isi berkas.")
            val done = ContentValues().apply {
                put(MediaStore.Downloads.IS_PENDING, 0)
            }
            resolver.update(uri, done, null, null)
            return "Download/SakuSkill/$safeName"
        }

        val dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        if (!dir.exists()) dir.mkdirs()
        val outFile = File(dir, safeName)
        outFile.writeBytes(bytes)
        MediaScannerConnection.scanFile(this, arrayOf(outFile.absolutePath), arrayOf(mimeType), null)
        return outFile.absolutePath
    }

    private fun openWithExternalApp(fileName: String, mimeType: String, bytes: ByteArray): Boolean {
        val safeName = sanitizeFileName(fileName)
        val cacheDir = File(this.cacheDir, "shared_attachments")
        if (!cacheDir.exists()) cacheDir.mkdirs()
        val tempFile = File(cacheDir, safeName)
        tempFile.writeBytes(bytes)

        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", tempFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
