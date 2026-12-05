package com.sakeenah.sakeenah

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import androidx.core.content.ContextCompat

/**
 * Keeps recitation going with the screen off and gives it notification,
 * lock-screen and headset controls.
 *
 * The audio itself plays in the Flutter engine (audioplayers); this service
 * holds the process at foreground priority while something is loaded, shows
 * a media notification tied to a [MediaSession], and relays the controls back
 * to Dart through [commandListener].
 */
class MediaPlaybackService : Service() {

    companion object {
        private const val ACTION_UPDATE = "com.sakeenah.sakeenah.media.UPDATE"
        private const val ACTION_COMMAND = "com.sakeenah.sakeenah.media.COMMAND"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_SUBTITLE = "subtitle"
        private const val EXTRA_PLAYING = "isPlaying"
        private const val EXTRA_CAN_SKIP = "canSkip"
        private const val EXTRA_COMMAND = "command"
        private const val CHANNEL_ID = "sakeenah_playback"
        private const val NOTIFICATION_ID = 7001

        /** Set by MainActivity: forwards a control ("play", "next", ...) to Dart. */
        @Volatile
        var commandListener: ((String) -> Unit)? = null

        @Volatile
        private var instance: MediaPlaybackService? = null

        /**
         * Shows or refreshes the playback controls. The first call starts the
         * foreground service (playback was just started by the user, so the
         * app is in the foreground); later calls update the running service.
         */
        fun update(
            context: Context,
            title: String,
            subtitle: String,
            isPlaying: Boolean,
            canSkip: Boolean
        ): Boolean {
            val running = instance
            if (running != null) {
                running.applyState(title, subtitle, isPlaying, canSkip)
                return true
            }
            val intent = Intent(context, MediaPlaybackService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUBTITLE, subtitle)
                putExtra(EXTRA_PLAYING, isPlaying)
                putExtra(EXTRA_CAN_SKIP, canSkip)
            }
            return try {
                ContextCompat.startForegroundService(context, intent)
                true
            } catch (_: Exception) {
                false
            }
        }

        fun stop() {
            instance?.shutdown()
        }
    }

    private var session: MediaSession? = null
    private var title = ""
    private var subtitle = ""
    private var playing = false
    private var canSkip = false
    private var isForeground = false

    override fun onCreate() {
        super.onCreate()
        instance = this
        ensureChannel()
        session = MediaSession(this, "SakeenahRecitation").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = send("play")
                override fun onPause() = send("pause")
                override fun onSkipToNext() = send("next")
                override fun onSkipToPrevious() = send("previous")
                override fun onStop() = send("stop")
            })
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                setFlags(
                    MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                        MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
                )
            }
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> applyState(
                intent.getStringExtra(EXTRA_TITLE) ?: title,
                intent.getStringExtra(EXTRA_SUBTITLE) ?: subtitle,
                intent.getBooleanExtra(EXTRA_PLAYING, playing),
                intent.getBooleanExtra(EXTRA_CAN_SKIP, canSkip)
            )
            ACTION_COMMAND -> intent.getStringExtra(EXTRA_COMMAND)?.let { send(it) }
        }
        if (!isForeground) {
            // Started without content (e.g. restarted by the system after the
            // app was gone): there is nothing to control.
            shutdown()
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The app was swiped away: the Flutter engine (and the audio) is gone.
        shutdown()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        session?.isActive = false
        session?.release()
        session = null
        super.onDestroy()
    }

    fun applyState(title: String, subtitle: String, isPlaying: Boolean, canSkip: Boolean) {
        this.title = title
        this.subtitle = subtitle
        this.playing = isPlaying
        this.canSkip = canSkip

        session?.let { s ->
            s.setMetadata(
                MediaMetadata.Builder()
                    .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                    .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
                    .putString(MediaMetadata.METADATA_KEY_ALBUM, "سَكِينة")
                    .build()
            )
            var actions = PlaybackState.ACTION_PLAY or
                PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_STOP
            if (canSkip) {
                actions = actions or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS
            }
            s.setPlaybackState(
                PlaybackState.Builder()
                    .setActions(actions)
                    .setState(
                        if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                        PlaybackState.PLAYBACK_POSITION_UNKNOWN,
                        if (isPlaying) 1f else 0f
                    )
                    .build()
            )
        }

        val notification = buildNotification()
        if (isForeground) {
            notificationManager()?.notify(NOTIFICATION_ID, notification)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForeground = true
        } catch (_: Exception) {
            // Not allowed right now (e.g. started from the background on
            // Android 12+): recitation still plays, just without the controls.
            stopSelf()
        }
    }

    fun shutdown() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        isForeground = false
        stopSelf()
    }

    private fun send(command: String) {
        val listener = commandListener
        if (listener == null) {
            // The app's engine is gone, so nothing is playing any more.
            shutdown()
            return
        }
        listener(command)
    }

    private fun notificationManager(): NotificationManager? =
        getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = notificationManager() ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "التلاوة الجارية",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "أزرار التحكم في التلاوة من شاشة القفل والإشعارات"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun pendingFlags(): Int {
        val immutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE
        } else {
            0
        }
        return PendingIntent.FLAG_UPDATE_CURRENT or immutable
    }

    private fun commandIntent(command: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).apply {
            action = ACTION_COMMAND
            putExtra(EXTRA_COMMAND, command)
        }
        return PendingIntent.getService(this, requestCode, intent, pendingFlags())
    }

    private fun openAppIntent(): PendingIntent? {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return null
        launch.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        return PendingIntent.getActivity(this, 0, launch, pendingFlags())
    }

    private fun controlAction(icon: Int, label: String, command: String, requestCode: Int): Notification.Action {
        val pi = commandIntent(command, requestCode)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Notification.Action.Builder(Icon.createWithResource(this, icon), label, pi).build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Action.Builder(icon, label, pi).build()
        }
    }

    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val actions = mutableListOf<Notification.Action>()
        if (canSkip) {
            actions.add(controlAction(android.R.drawable.ic_media_previous, "السابقة", "previous", 11))
        }
        actions.add(
            if (playing) {
                controlAction(android.R.drawable.ic_media_pause, "إيقاف مؤقت", "pause", 12)
            } else {
                controlAction(android.R.drawable.ic_media_play, "تشغيل", "play", 13)
            }
        )
        if (canSkip) {
            actions.add(controlAction(android.R.drawable.ic_media_next, "التالية", "next", 14))
        }
        actions.add(controlAction(android.R.drawable.ic_menu_close_clear_cancel, "إيقاف", "stop", 15))
        actions.forEach { builder.addAction(it) }

        val compact = if (canSkip) intArrayOf(0, 1, 2) else intArrayOf(0)
        val style = Notification.MediaStyle().setShowActionsInCompactView(*compact)
        session?.let { style.setMediaSession(it.sessionToken) }

        builder
            .setSmallIcon(R.drawable.ic_stat_sakeenah)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setDeleteIntent(commandIntent("stop", 16))
            .setOngoing(playing)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setStyle(style)
        openAppIntent()?.let { builder.setContentIntent(it) }
        return builder.build()
    }
}
