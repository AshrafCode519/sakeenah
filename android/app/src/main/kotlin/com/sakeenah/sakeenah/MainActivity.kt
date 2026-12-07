package com.sakeenah.sakeenah

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val updaterChannelName = "com.sakeenah.sakeenah/updater"
    private val notificationsChannelName = "com.sakeenah.sakeenah/notifications"
    private val compassChannelName = "com.sakeenah.sakeenah/compass"
    private val locationChannelName = "com.sakeenah.sakeenah/location"
    private val mediaChannelName = "com.sakeenah.sakeenah/media"
    private val widgetsChannelName = "com.sakeenah.sakeenah/widgets"
    private var mediaCommandListener: ((String) -> Unit)? = null
    private val notificationPermRequestCode = 1001
    private val locationPermRequestCode = 1002
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingLocationResult: MethodChannel.Result? = null
    private val alarmExecutor = Executors.newSingleThreadExecutor()
    private val ioExecutor = Executors.newSingleThreadExecutor()

    // Backup files go through the system file dialogs, so the user picks a
    // folder they can find again (Downloads, Drive, ...) and no storage
    // permission is needed on any Android version.
    private val createDocumentRequestCode = 2001
    private val openDocumentRequestCode = 2002
    private val maxTextFileBytes = 5 * 1024 * 1024
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingOpenResult: MethodChannel.Result? = null
    private val locationHelper by lazy { DeviceLocationHelper(applicationContext, ioExecutor) }

    // The user's own adhan: picked with the system dialog and copied into
    // filesDir/adhan, so it keeps playing if the original is moved.
    private val openAudioRequestCode = 2003
    private val maxAdhanFileBytes = 25L * 1024 * 1024
    private var pendingAudioResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        stopAdhanIfAsked(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        stopAdhanIfAsked(intent)
    }

    /** Tapping the notification of a playing adhan opens the app and stops it. */
    private fun stopAdhanIfAsked(intent: Intent?) {
        if (intent != null &&
            intent.getBooleanExtra(AdhanPlaybackService.EXTRA_STOP_ADHAN, false)
        ) {
            AdhanPlaybackService.stop()
            intent.removeExtra(AdhanPlaybackService.EXTRA_STOP_ADHAN)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmScheduler.ensureChannels(this)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, compassChannelName)
            .setStreamHandler(CompassStreamHandler(this))

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, locationChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCurrentLocation" -> requestLocationAsync(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidgets" -> {
                        val args = call.arguments as? Map<*, *>
                        if (args != null) {
                            HomeWidgetStore.saveFromFlutter(applicationContext, args)
                            SakeenahWidgets.refreshAll(applicationContext)
                        }
                        result.success(null)
                    }
                    "consumeWidgetDhikrDelta" -> {
                        result.success(HomeWidgetStore.consumeDhikrDelta(applicationContext))
                    }
                    else -> result.notImplemented()
                }
            }

        val mediaChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannelName)
        mediaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updatePlayback" -> {
                    result.success(
                        MediaPlaybackService.update(
                            context = this,
                            title = call.argument<String>("title") ?: "سَكِينة",
                            subtitle = call.argument<String>("subtitle") ?: "",
                            isPlaying = call.argument<Boolean>("isPlaying") ?: false,
                            canSkip = call.argument<Boolean>("canSkip") ?: false
                        )
                    )
                }
                "stopPlayback" -> {
                    MediaPlaybackService.stop()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        val listener: (String) -> Unit = { command ->
            runOnUiThread {
                mediaChannel.invokeMethod("onMediaCommand", mapOf("command" to command))
            }
        }
        mediaCommandListener = listener
        MediaPlaybackService.commandListener = listener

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
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            result.success(saveImageToDeviceGallery(bytes, fileName))
                        } else {
                            // Android 9 and older: without the storage
                            // permission the app can only write to its own
                            // private folder, where the user never finds the
                            // card. The system "save as" dialog lets them put
                            // it in Pictures, Downloads, etc. instead; it
                            // returns the file's name, or null if cancelled.
                            startCreateDocument(bytes, fileName, "image/png", result)
                        }
                    }
                    "shareText" -> {
                        val title = call.argument<String>("title") ?: "سَكِينة"
                        val text = call.argument<String>("text") ?: ""
                        result.success(launchShareText(title, text))
                    }
                    "saveTextFile" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "sakeenah_backup.json"
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        if (bytes == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        startCreateDocument(bytes, fileName, mimeType, result)
                    }
                    "openTextFile" -> {
                        startOpenDocument(result)
                    }
                    "installApk" -> {
                        result.success(installDownloadedApk(call.argument<String>("path")))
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
                    "replaceScheduledNotifications" -> {
                        val raw = call.argument<List<Any?>>("alarms") ?: emptyList()
                        val alarms = raw.mapNotNull { item ->
                            (item as? Map<*, *>)?.let { AlarmScheduler.StoredAlarm.fromMap(it) }
                        }
                        val appContext = applicationContext
                        // ~150 alarms: keep the binder calls off the UI thread.
                        alarmExecutor.execute {
                            val count = try {
                                AlarmScheduler.replaceAll(appContext, alarms)
                            } catch (_: Exception) {
                                0
                            }
                            runOnUiThread { result.success(count) }
                        }
                    }
                    "getAlertStatus" -> {
                        result.success(
                            mapOf(
                                "notificationsGranted" to AlarmScheduler.notificationsAllowed(this),
                                "exactAlarmsAllowed" to AlarmScheduler.canScheduleExact(this),
                                "batteryUnrestricted" to isIgnoringBatteryOptimizations(),
                                "sdkInt" to Build.VERSION.SDK_INT
                            )
                        )
                    }
                    "openNotificationSettings" -> {
                        result.success(openNotificationSettings())
                    }
                    "openExactAlarmSettings" -> {
                        result.success(openExactAlarmSettings())
                    }
                    "openBatteryOptimizationSettings" -> {
                        result.success(
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                                startSettingsIntent(
                                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                )
                        )
                    }
                    "pickAdhanFile" -> startPickAudio(result)
                    "stopAdhan" -> {
                        AdhanPlaybackService.stop()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        // The Flutter engine (and the audio playing in it) goes with this
        // activity, so the playback controls go too.
        if (MediaPlaybackService.commandListener === mediaCommandListener) {
            MediaPlaybackService.commandListener = null
            MediaPlaybackService.stop()
        }
        alarmExecutor.shutdown()
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun startCreateDocument(
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
        result: MethodChannel.Result
    ) {
        pendingSaveResult?.success(null)
        pendingSaveResult = result
        pendingSaveBytes = bytes
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        try {
            startActivityForResult(intent, createDocumentRequestCode)
        } catch (_: Exception) {
            pendingSaveResult = null
            pendingSaveBytes = null
            result.error("NO_PICKER", "No document picker available", null)
        }
    }

    private fun startOpenDocument(result: MethodChannel.Result) {
        pendingOpenResult?.success(null)
        pendingOpenResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // Many file managers label .json as octet-stream or text.
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/json", "text/plain", "application/octet-stream")
            )
        }
        try {
            startActivityForResult(intent, openDocumentRequestCode)
        } catch (_: Exception) {
            pendingOpenResult = null
            result.error("NO_PICKER", "No document picker available", null)
        }
    }

    private fun startPickAudio(result: MethodChannel.Result) {
        pendingAudioResult?.success(null)
        pendingAudioResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "audio/*"
        }
        try {
            startActivityForResult(intent, openAudioRequestCode)
        } catch (_: Exception) {
            pendingAudioResult = null
            result.error("NO_PICKER", "No document picker available", null)
        }
    }

    /**
     * Copies the picked audio into filesDir/adhan as custom_<time>.<ext>,
     * replacing an earlier pick. Returns the error code on failure.
     */
    private fun copyAdhanFile(uri: Uri): Pair<Map<String, String>?, String?> {
        val name = displayNameOf(uri) ?: "adhan"
        var ext = name.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty() || ext.length > 5 || !ext.all { it.isLetterOrDigit() }) {
            ext = android.webkit.MimeTypeMap.getSingleton()
                .getExtensionFromMimeType(contentResolver.getType(uri)) ?: "mp3"
        }
        val dir = File(filesDir, "adhan").apply { mkdirs() }
        val part = File(dir, "picking.part")
        try {
            val input = contentResolver.openInputStream(uri) ?: return null to "READ_FAILED"
            var total = 0L
            input.use { inp ->
                FileOutputStream(part).use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val n = inp.read(buffer)
                        if (n < 0) break
                        total += n
                        if (total > maxAdhanFileBytes) {
                            break
                        }
                        out.write(buffer, 0, n)
                    }
                }
            }
            if (total > maxAdhanFileBytes) {
                part.delete()
                return null to "TOO_LARGE"
            }
            dir.listFiles()?.filter { it.name.startsWith("custom_") }?.forEach { it.delete() }
            val target = File(dir, "custom_${System.currentTimeMillis()}.$ext")
            if (!part.renameTo(target)) {
                part.delete()
                return null to "READ_FAILED"
            }
            return mapOf("path" to target.absolutePath, "name" to name) to null
        } catch (_: Exception) {
            part.delete()
            return null to "READ_FAILED"
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            openAudioRequestCode -> {
                val result = pendingAudioResult ?: return
                pendingAudioResult = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return
                }
                ioExecutor.execute {
                    val (picked, error) = copyAdhanFile(uri)
                    runOnUiThread {
                        if (picked != null) {
                            result.success(picked)
                        } else {
                            result.error(error ?: "READ_FAILED", "Could not use the file", null)
                        }
                    }
                }
            }
            createDocumentRequestCode -> {
                val result = pendingSaveResult ?: return
                val bytes = pendingSaveBytes
                pendingSaveResult = null
                pendingSaveBytes = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
                    result.success(null)
                    return
                }
                ioExecutor.execute {
                    val ok = writeToUri(uri, bytes)
                    val name = if (ok) displayNameOf(uri) ?: uri.lastPathSegment else null
                    runOnUiThread {
                        if (ok) {
                            result.success(name ?: "")
                        } else {
                            result.error("WRITE_FAILED", "Could not write the file", null)
                        }
                    }
                }
            }
            openDocumentRequestCode -> {
                val result = pendingOpenResult ?: return
                pendingOpenResult = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    result.success(null)
                    return
                }
                ioExecutor.execute {
                    val text = try {
                        contentResolver.openInputStream(uri)?.use { readCapped(it) }
                    } catch (_: Exception) {
                        null
                    }
                    runOnUiThread {
                        if (text != null) {
                            result.success(text)
                        } else {
                            result.error("READ_FAILED", "Could not read the file", null)
                        }
                    }
                }
            }
        }
    }

    private fun writeToUri(uri: Uri, bytes: ByteArray): Boolean {
        // "wt" truncates when overwriting; some providers only accept "w".
        for (mode in arrayOf("wt", "w")) {
            try {
                val stream = contentResolver.openOutputStream(uri, mode) ?: continue
                stream.use {
                    it.write(bytes)
                    it.flush()
                }
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun readCapped(input: InputStream): String? {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(16 * 1024)
        var total = 0
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            total += n
            if (total > maxTextFileBytes) return null
            out.write(buffer, 0, n)
        }
        var text = String(out.toByteArray(), Charsets.UTF_8)
        if (text.startsWith("﻿")) text = text.substring(1)
        return text
    }

    private fun displayNameOf(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
        } catch (_: Exception) {
            null
        }
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return true
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun openNotificationSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            }
            if (startSettingsIntent(intent)) return true
        }
        return startSettingsIntent(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)
            )
        )
    }

    private fun openExactAlarmSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        val intent = Intent(
            Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
            Uri.parse("package:$packageName")
        )
        if (startSettingsIntent(intent)) return true
        return startSettingsIntent(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)
            )
        )
    }

    private fun startSettingsIntent(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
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
        if (requestCode == locationPermRequestCode) {
            val result = pendingLocationResult ?: return
            pendingLocationResult = null
            if (hasLocationPermission()) {
                deliverLocation(result)
            } else {
                result.error("PERMISSION_DENIED", "Location permission denied", null)
            }
        }
    }

    private fun hasLocationPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestLocationAsync(result: MethodChannel.Result) {
        if (hasLocationPermission()) {
            deliverLocation(result)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.error("PERMISSION_DENIED", "Location permission missing", null)
            return
        }
        pendingLocationResult?.error("CANCELLED", "Superseded by a newer request", null)
        pendingLocationResult = result
        requestPermissions(
            arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION),
            locationPermRequestCode
        )
    }

    private fun deliverLocation(result: MethodChannel.Result) {
        locationHelper.fetch { data, errorCode ->
            if (data != null) {
                result.success(data)
            } else {
                result.error(errorCode ?: "UNAVAILABLE", "Location unavailable", null)
            }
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
                // Older versions go through startCreateDocument instead.
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Opens the system installer for an update APK the app downloaded into
     * cache/updates. Returns "started", "permission_required" (the "install
     * unknown apps" settings page was opened; the user allows it and taps
     * install again) or "failed". Android itself refuses an APK not signed
     * with the same key as the installed app.
     */
    private fun installDownloadedApk(path: String?): String {
        if (path.isNullOrBlank()) return "failed"
        return try {
            val updatesDir = File(cacheDir, "updates").canonicalFile
            val apk = File(path).canonicalFile
            if (!apk.isFile ||
                apk.parentFile != updatesDir ||
                !apk.name.endsWith(".apk", ignoreCase = true)
            ) {
                return "failed"
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                val settings = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                )
                return if (startSettingsIntent(settings)) "permission_required" else "failed"
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            "started"
        } catch (_: Exception) {
            "failed"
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
