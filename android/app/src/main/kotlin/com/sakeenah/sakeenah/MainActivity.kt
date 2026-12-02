package com.sakeenah.sakeenah

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val updaterChannelName = "com.sakeenah.sakeenah/updater"
    private val notificationsChannelName = "com.sakeenah.sakeenah/notifications"
    private val notificationPermRequestCode = 1001
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmScheduler.ensureChannels(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val parsed = Uri.parse(url.trim())
                            val scheme = parsed.scheme?.lowercase()
                            if (scheme != "https" && scheme != "http") {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val intent = Intent(Intent.ACTION_VIEW, parsed).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "getStoragePaths" -> {
                        result.success(
                            mapOf(
                                "filesDir" to filesDir.absolutePath,
                                "cacheDir" to cacheDir.absolutePath
                            )
                        )
                    }
                    "saveImageToGallery" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "sakeenah_card.png"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        result.success(saveImageToDeviceGallery(bytes, fileName))
                    }
                    "shareText" -> {
                        val title = call.argument<String>("title") ?: "سَكِينة"
                        val text = call.argument<String>("text") ?: ""
                        result.success(launchShareText(title, text))
                    }
                    "shareImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "sakeenah_card.png"
                        val caption = call.argument<String>("caption") ?: ""
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(launchShareImage(bytes, fileName, caption))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> {
                        requestNotificationPermissionAsync(result)
                    }
                    "showNotification" -> {
                        val title = call.argument<String>("title") ?: "سَكِينة"
                        val body = call.argument<String>("body") ?: ""
                        val id = call.argument<Int>("id") ?: 100
                        val isPrayer = id in 300..309 || id in 400..406
                        result.success(
                            AlarmScheduler.showNotification(
                                context = this,
                                title = title,
                                body = body,
                                id = id,
                                isPrayerAlarm = isPrayer
                            )
                        )
                    }
                    "scheduleNotification" -> {
                        val title = call.argument<String>("title") ?: "سَكِينة"
                        val body = call.argument<String>("body") ?: ""
                        val id = call.argument<Int>("id") ?: 400
                        val triggerAtMs = call.argument<Number>("triggerAtMs")?.toLong() ?: 0L
                        result.success(
                            AlarmScheduler.scheduleAlarm(
                                context = this,
                                id = id,
                                title = title,
                                body = body,
                                triggerAtMs = triggerAtMs,
                                persist = true
                            )
                        )
                    }
                    "cancelScheduledNotification" -> {
                        val id = call.argument<Int>("id") ?: 400
                        result.success(AlarmScheduler.cancelAlarm(this, id))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestNotificationPermissionAsync(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            pendingPermissionResult?.success(false)
            pendingPermissionResult = null
        }
        pendingPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationPermRequestCode
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationPermRequestCode) {
            val granted =
                grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }

    private fun saveImageToDeviceGallery(bytes: ByteArray, fileName: String): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(
                        MediaStore.Images.Media.RELATIVE_PATH,
                        Environment.DIRECTORY_PICTURES + File.separator + "Sakeenah"
                    )
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return null
                contentResolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                }
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                "Pictures/Sakeenah/$fileName"
            } else {
                val picDir = File(filesDir, "Pictures")
                if (!picDir.exists()) picDir.mkdirs()
                val file = File(picDir, fileName)
                FileOutputStream(file).use {
                    it.write(bytes)
                    it.flush()
                }
                file.absolutePath
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun launchShareText(title: String, text: String): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, title)
                putExtra(Intent.EXTRA_TEXT, text)
            }
            val chooser = Intent.createChooser(intent, title).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchShareImage(bytes: ByteArray, fileName: String, caption: String): Boolean {
        return try {
            val shareDir = File(cacheDir, "shared_cards")
            if (!shareDir.exists()) shareDir.mkdirs()
            val outFile = File(shareDir, fileName)
            FileOutputStream(outFile).use {
                it.write(bytes)
                it.flush()
            }
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                outFile
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (caption.isNotBlank()) {
                    putExtra(Intent.EXTRA_TEXT, caption)
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(intent, "مشاركة بطاقة الآية").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }
}
