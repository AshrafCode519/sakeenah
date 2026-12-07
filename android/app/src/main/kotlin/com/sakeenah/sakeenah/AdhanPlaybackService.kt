package com.sakeenah.sakeenah

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.content.ContextCompat
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * Plays the full adhan when a prayer alarm fires, as a foreground service
 * with the prayer's notification and a stop button.
 *
 * It plays at the notification volume and only when the phone may make
 * sound: not on silent or vibrate, not under Do Not Disturb, not during a
 * call. Stopping: the notification's button, swiping it away, tapping it
 * (which opens the app), or another app taking the audio (a call). It also
 * stops after [MAX_PLAY_MS] whatever the file's length.
 */
class AdhanPlaybackService : Service(), AudioManager.OnAudioFocusChangeListener {

    companion object {
        private const val ACTION_PLAY = "com.sakeenah.sakeenah.adhan.PLAY"
        private const val ACTION_STOP = "com.sakeenah.sakeenah.adhan.STOP"
        private const val ACTION_DISMISS = "com.sakeenah.sakeenah.adhan.DISMISS"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_BODY = "body"
        private const val EXTRA_NOTIFY_ID = "notifyId"
        private const val EXTRA_SOUND_ASSET = "soundAsset"
        private const val EXTRA_SOUND_FILE = "soundFile"
        private const val MAX_PLAY_MS = 8 * 60 * 1000L

        /** On the launch intent of the notification: opening the app stops the adhan. */
        const val EXTRA_STOP_ADHAN = "sakeenah_stop_adhan"

        @Volatile
        private var instance: AdhanPlaybackService? = null

        /** Notifications shown, ringer on, no Do Not Disturb, no call. */
        fun canPlayNow(context: Context): Boolean {
            if (!AlarmScheduler.notificationsAllowed(context)) return false
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                ?: return false
            if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return false
            if (audio.mode == AudioManager.MODE_IN_CALL ||
                audio.mode == AudioManager.MODE_IN_COMMUNICATION ||
                audio.mode == AudioManager.MODE_RINGTONE
            ) {
                return false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                // 0 is "unknown"; 2-4 are the Do Not Disturb modes.
                if (manager != null &&
                    manager.currentInterruptionFilter > NotificationManager.INTERRUPTION_FILTER_ALL
                ) {
                    return false
                }
            }
            return true
        }

        /**
         * Starts the adhan. False when it cannot play now or Android refuses
         * to start the service; the caller then shows a plain notification.
         */
        fun start(
            context: Context,
            title: String,
            body: String,
            notifyId: Int,
            soundAsset: String?,
            soundFile: String?
        ): Boolean {
            if (soundAsset.isNullOrEmpty() && soundFile.isNullOrEmpty()) return false
            if (!canPlayNow(context)) return false
            val intent = Intent(context, AdhanPlaybackService::class.java).apply {
                action = ACTION_PLAY
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_NOTIFY_ID, notifyId)
                putExtra(EXTRA_SOUND_ASSET, soundAsset)
                putExtra(EXTRA_SOUND_FILE, soundFile)
            }
            return try {
                // Allowed from the background because an exact alarm fired.
                ContextCompat.startForegroundService(context, intent)
                true
            } catch (_: Exception) {
                false
            }
        }

        /** Stops a playing adhan and leaves its notification in the shade. */
        fun stop() {
            instance?.finish(keepNotification = true)
        }
    }

    private val attributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_NOTIFICATION)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { finish(keepNotification = true) }

    private var player: MediaPlayer? = null
    private var focusRequest: AudioFocusRequest? = null
    private var hasFocus = false
    private var isForeground = false
    private var notifyId = 400
    private var title = ""
    private var body = ""

    override fun onCreate() {
        super.onCreate()
        instance = this
        AlarmScheduler.ensureChannels(this)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY -> play(intent)
            ACTION_STOP -> finish(keepNotification = true)
            ACTION_DISMISS -> finish(keepNotification = false)
            else -> if (!isForeground) stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(timeout)
        releasePlayer()
        abandonFocus()
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onAudioFocusChange(focusChange: Int) {
        // A call or another app's audio takes over: stop rather than resume
        // halfway through. Short sounds that only duck us are ignored.
        if (focusChange == AudioManager.AUDIOFOCUS_LOSS ||
            focusChange == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
        ) {
            finish(keepNotification = true)
        }
    }

    private fun play(intent: Intent) {
        val newNotifyId = intent.getIntExtra(EXTRA_NOTIFY_ID, 400)
        if (isForeground && player != null) {
            // A new adhan while another still plays: the old one ends here.
            handler.removeCallbacks(timeout)
            releasePlayer()
            if (newNotifyId != notifyId) {
                notificationManager()?.notify(notifyId, buildNotification(playing = false))
            }
        }
        notifyId = newNotifyId
        title = intent.getStringExtra(EXTRA_TITLE) ?: "سَكِينة"
        body = intent.getStringExtra(EXTRA_BODY) ?: ""

        try {
            val notification = buildNotification(playing = true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    notifyId,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(notifyId, notification)
            }
            isForeground = true
        } catch (_: Exception) {
            // Android refused (e.g. the alarm fired late, not as an exact
            // alarm): the chime notification instead.
            showFallback()
            stopSelf()
            return
        }

        val mp = MediaPlayer()
        try {
            mp.setAudioAttributes(attributes)
            mp.setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            setSource(
                mp,
                intent.getStringExtra(EXTRA_SOUND_ASSET),
                intent.getStringExtra(EXTRA_SOUND_FILE)
            )
            mp.setOnPreparedListener {
                requestFocus()
                it.start()
            }
            mp.setOnCompletionListener { finish(keepNotification = true) }
            mp.setOnErrorListener { _, _, _ ->
                fail()
                true
            }
            player = mp
            mp.prepareAsync()
            handler.postDelayed(timeout, MAX_PLAY_MS)
        } catch (_: Exception) {
            mp.release()
            if (player === mp) player = null
            fail()
        }
    }

    /** The user's file, or the Flutter asset inside the APK. */
    private fun setSource(mp: MediaPlayer, soundAsset: String?, soundFile: String?) {
        if (!soundFile.isNullOrEmpty()) {
            mp.setDataSource(soundFile)
            return
        }
        val asset = soundAsset ?: throw IOException("no sound")
        val key = "flutter_assets/$asset"
        try {
            // MP3s are stored uncompressed in the APK, so they open directly.
            assets.openFd(key).use { fd ->
                mp.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
            }
        } catch (_: IOException) {
            val copy = File(cacheDir, "adhan_" + File(asset).name)
            if (!copy.exists()) {
                val part = File(cacheDir, copy.name + ".part")
                assets.open(key).use { input ->
                    FileOutputStream(part).use { output -> input.copyTo(output) }
                }
                part.renameTo(copy)
            }
            mp.setDataSource(copy.absolutePath)
        }
    }

    /** The file could not be played: the chime notification instead. */
    private fun fail() {
        handler.removeCallbacks(timeout)
        releasePlayer()
        abandonFocus()
        if (isForeground) {
            stopForegroundCompat(remove = true)
            isForeground = false
        }
        showFallback()
        stopSelf()
    }

    private fun showFallback() {
        AlarmScheduler.showNotification(
            context = this,
            title = title,
            body = body,
            id = notifyId,
            isPrayerAlarm = true,
            alert = AlarmScheduler.ALERT_CHIME
        )
    }

    fun finish(keepNotification: Boolean) {
        handler.removeCallbacks(timeout)
        releasePlayer()
        abandonFocus()
        if (isForeground) {
            if (keepNotification) {
                stopForegroundCompat(remove = false)
                // The same notification, without the stop button.
                notificationManager()?.notify(notifyId, buildNotification(playing = false))
            } else {
                stopForegroundCompat(remove = true)
            }
            isForeground = false
        }
        stopSelf()
    }

    private fun releasePlayer() {
        val mp = player ?: return
        player = null
        try {
            mp.stop()
        } catch (_: Exception) {
        }
        mp.release()
    }

    private fun requestFocus() {
        val audio = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes)
                .setOnAudioFocusChangeListener(this, handler)
                .build()
            focusRequest = request
            hasFocus = audio.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            hasFocus = audio.requestAudioFocus(
                this,
                AudioManager.STREAM_NOTIFICATION,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonFocus() {
        if (!hasFocus) return
        hasFocus = false
        val audio = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audio.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audio.abandonAudioFocus(this)
        }
        focusRequest = null
    }

    private fun stopForegroundCompat(remove: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(if (remove) STOP_FOREGROUND_REMOVE else STOP_FOREGROUND_DETACH)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(remove)
        }
    }

    private fun notificationManager(): NotificationManager? =
        getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private fun pendingFlags(): Int {
        val immutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE
        } else {
            0
        }
        return PendingIntent.FLAG_UPDATE_CURRENT or immutable
    }

    private fun serviceIntent(action: String, requestCode: Int): PendingIntent =
        PendingIntent.getService(
            this,
            requestCode,
            Intent(this, AdhanPlaybackService::class.java).setAction(action),
            pendingFlags()
        )

    private fun openAppIntent(): PendingIntent? {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return null
        launch.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        launch.putExtra(EXTRA_STOP_ADHAN, true)
        return PendingIntent.getActivity(this, 7101, launch, pendingFlags())
    }

    private fun buildNotification(playing: Boolean): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, AlarmScheduler.ADHAN_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_sakeenah)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setOngoing(playing)
            .setAutoCancel(!playing)
        openAppIntent()?.let { builder.setContentIntent(it) }
        if (playing) {
            val stop = serviceIntent(ACTION_STOP, 7102)
            val label = "إيقاف الأذان"
            val icon = android.R.drawable.ic_lock_silent_mode
            builder.addAction(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    Notification.Action.Builder(Icon.createWithResource(this, icon), label, stop).build()
                } else {
                    @Suppress("DEPRECATION")
                    Notification.Action.Builder(icon, label, stop).build()
                }
            )
            builder.setDeleteIntent(serviceIntent(ACTION_DISMISS, 7103))
        }
        return builder.build()
    }
}
