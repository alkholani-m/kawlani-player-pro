package com.alkawlani.kawlani_player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaMetadata
import android.media.MediaMetadataRetriever
import android.media.ThumbnailUtils
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.util.Size
import androidx.core.content.ContextCompat
import java.io.File
import java.util.concurrent.Executors

class KawlaniMediaService : Service() {
    companion object {
        const val CHANNEL_ID = "kawlani_bg_audio_channel"
        const val NOTIFICATION_ID = 7071

        const val ACTION_START_OR_UPDATE = "com.alkawlani.kawlani_player.SERVICE_UPDATE"
        const val ACTION_STOP_SERVICE = "com.alkawlani.kawlani_player.SERVICE_STOP"

        const val ACTION_PREV = "com.alkawlani.kawlani_player.BG_PREV"
        const val ACTION_TOGGLE_PLAY = "com.alkawlani.kawlani_player.BG_TOGGLE_PLAY"
        const val ACTION_NEXT = "com.alkawlani.kawlani_player.BG_NEXT"
        const val ACTION_CYCLE_MODE = "com.alkawlani.kawlani_player.BG_CYCLE_MODE"
        const val ACTION_CLOSE = "com.alkawlani.kawlani_player.BG_CLOSE"

        var onMediaCommand: ((String, Any?) -> Unit)? = null
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val bgExecutor = Executors.newSingleThreadExecutor()
    private var mediaSession: MediaSession? = null
    private var wakeLock: PowerManager.WakeLock? = null

    private var currentTitle: String = "KAWLANI Player"
    private var currentPath: String? = null
    private var currentThumb: Bitmap? = null
    private var defaultAccentColor: Int = 0xFF10B981.toInt()
    private var dominantColor: Int = 0xFF10B981.toInt()
    private var isLooping: Boolean = false
    private var autoContinue: Boolean = true
    private var isPlaying: Boolean = true

    private val actionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_PREV -> {
                    dispatchToFlutter("onNotificationPrevious", null)
                }
                ACTION_TOGGLE_PLAY -> {
                    isPlaying = !isPlaying
                    updateWakeLock()
                    dispatchToFlutter("onNotificationTogglePlay", isPlaying)
                    postForegroundNotification()
                }
                ACTION_NEXT -> {
                    dispatchToFlutter("onNotificationNext", null)
                }
                ACTION_CYCLE_MODE -> {
                    if (!isLooping && autoContinue) {
                        isLooping = true
                        autoContinue = false
                    } else if (isLooping) {
                        isLooping = false
                        autoContinue = false
                    } else {
                        isLooping = false
                        autoContinue = true
                    }
                    dispatchToFlutter(
                        "onNotificationModeChanged",
                        mapOf("loop" to isLooping, "autoContinue" to autoContinue)
                    )
                    postForegroundNotification()
                }
                ACTION_CLOSE -> {
                    isPlaying = false
                    updateWakeLock()
                    dispatchToFlutter("onNotificationClose", null)
                    stopSelfSafely()
                }
            }
        }
    }

    private fun dispatchToFlutter(method: String, args: Any?) {
        mainHandler.post {
            onMediaCommand?.invoke(method, args)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        initMediaSession()
        registerButtonsReceiver()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP_SERVICE -> {
                stopSelfSafely()
                return START_NOT_STICKY
            }
            ACTION_START_OR_UPDATE, null -> {
                if (intent != null) {
                    currentTitle = intent.getStringExtra("title") ?: currentTitle
                    if (intent.hasExtra("accentColor")) {
                        defaultAccentColor = intent.getIntExtra("accentColor", defaultAccentColor)
                        if (currentThumb == null) {
                            dominantColor = defaultAccentColor
                        }
                    }
                    isLooping = intent.getBooleanExtra("loop", isLooping)
                    autoContinue = intent.getBooleanExtra("autoContinue", autoContinue)
                    isPlaying = intent.getBooleanExtra("isPlaying", isPlaying)

                    val newPath = intent.getStringExtra("path")
                    if (!newPath.isNullOrEmpty() && (newPath != currentPath || currentThumb == null)) {
                        currentPath = newPath
                        // نُبقي الصورة واللون السائد السابقين مؤقتاً حتى لا يومض الإشعار بالأخضر أثناء الانتقال
                        bgExecutor.execute {
                            val bmp = extractVideoThumbnail(newPath)
                            val color = bmp?.let { extractDominantColor(it) } ?: dominantColor
                            mainHandler.post {
                                if (currentPath == newPath) {
                                    if (bmp != null) {
                                        currentThumb = bmp
                                        dominantColor = color
                                    }
                                    postForegroundNotification()
                                }
                            }
                        }
                    }
                }
                updateWakeLock()
                postForegroundNotification()
            }
        }
        return START_STICKY
    }

    private fun updateWakeLock() {
        try {
            if (isPlaying) {
                if (wakeLock == null) {
                    val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                    wakeLock = pm.newWakeLock(
                        PowerManager.PARTIAL_WAKE_LOCK,
                        "KawlaniPlayer::BackgroundAudioWakeLock"
                    ).apply {
                        setReferenceCounted(false)
                    }
                }
                if (wakeLock?.isHeld == false) {
                    wakeLock?.acquire(6 * 60 * 60 * 1000L)
                }
            } else {
                if (wakeLock?.isHeld == true) {
                    wakeLock?.release()
                }
            }
        } catch (_: Exception) {}
    }

    private fun stopSelfSafely() {
        try {
            currentPath = null
            currentThumb = null
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        stopSelf()
    }

    private fun initMediaSession() {
        mediaSession = MediaSession(this, "KawlaniForegroundSession").apply {
            isActive = true
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    isPlaying = true
                    updateWakeLock()
                    dispatchToFlutter("onNotificationTogglePlay", true)
                    postForegroundNotification()
                }

                override fun onPause() {
                    isPlaying = false
                    updateWakeLock()
                    dispatchToFlutter("onNotificationTogglePlay", false)
                    postForegroundNotification()
                }

                override fun onSkipToNext() {
                    dispatchToFlutter("onNotificationNext", null)
                }

                override fun onSkipToPrevious() {
                    dispatchToFlutter("onNotificationPrevious", null)
                }
            })
        }
    }

    private fun registerButtonsReceiver() {
        val filter = IntentFilter().apply {
            addAction(ACTION_PREV)
            addAction(ACTION_TOGGLE_PLAY)
            addAction(ACTION_NEXT)
            addAction(ACTION_CYCLE_MODE)
            addAction(ACTION_CLOSE)
        }
        ContextCompat.registerReceiver(
            this,
            actionReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "KAWLANI Background Playback",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps audio playing when screen is turned off"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun pendingAction(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(action).setPackage(packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getBroadcast(this, requestCode, intent, flags)
    }

    private fun postForegroundNotification() {
        val openAppIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentPending = if (openAppIntent != null) {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            PendingIntent.getActivity(this, 0, openAppIntent, flags)
        } else null

        val modeTitle = when {
            isLooping -> "Repeat (1)"
            autoContinue -> "Auto Next"
            else -> "Stop After"
        }

        val modeIcon = when {
            isLooping -> android.R.drawable.ic_popup_sync
            autoContinue -> android.R.drawable.ic_media_ff
            else -> android.R.drawable.checkbox_off_background
        }

        val stateBuilder = PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or
                    PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS
            )
            .setState(
                if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,
                if (isPlaying) 1.0f else 0.0f
            )
        mediaSession?.setPlaybackState(stateBuilder.build())

        val metaBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, "KAWLANI Player • $modeTitle")
        if (currentThumb != null) {
            metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, currentThumb)
        }
        mediaSession?.setMetadata(metaBuilder.build())

        val mediaStyle = Notification.MediaStyle()
            .setMediaSession(mediaSession?.sessionToken)
            .setShowActionsInCompactView(0, 1, 2, 3)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText("KAWLANI Player • $modeTitle")
            .setContentIntent(contentPending)
            .setColor(dominantColor)
            .setColorized(true)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setStyle(mediaStyle)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_previous,
                    "Previous",
                    pendingAction(ACTION_PREV, 1)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    if (isPlaying) "Pause" else "Play",
                    pendingAction(ACTION_TOGGLE_PLAY, 2)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_next,
                    "Next",
                    pendingAction(ACTION_NEXT, 3)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    modeIcon,
                    modeTitle,
                    pendingAction(ACTION_CYCLE_MODE, 4)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Close",
                    pendingAction(ACTION_CLOSE, 5)
                ).build()
            )

        if (currentThumb != null) {
            builder.setLargeIcon(currentThumb)
        }

        val notification = builder.build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun extractVideoThumbnail(path: String): Bitmap? {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !path.startsWith("content://")) {
                val file = File(path)
                if (file.exists()) {
                    val bmp = ThumbnailUtils.createVideoThumbnail(file, Size(320, 320), null)
                    if (bmp != null) return bmp
                }
            }
        } catch (_: Exception) {}

        val retriever = MediaMetadataRetriever()
        return try {
            if (path.startsWith("content://")) {
                retriever.setDataSource(this, Uri.parse(path))
            } else {
                retriever.setDataSource(path)
            }
            retriever.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.getFrameAtTime(0L)
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }
    }

    private fun extractDominantColor(bitmap: Bitmap): Int {
        return try {
            val scaled = Bitmap.createScaledBitmap(bitmap, 16, 16, true)
            var rSum = 0L
            var gSum = 0L
            var bSum = 0L
            var count = 0L
            for (x in 0 until scaled.width) {
                for (y in 0 until scaled.height) {
                    val pixel = scaled.getPixel(x, y)
                    rSum += Color.red(pixel)
                    gSum += Color.green(pixel)
                    bSum += Color.blue(pixel)
                    count++
                }
            }
            if (count == 0L) return defaultAccentColor
            val r = ((rSum / count) * 0.72).toInt().coerceIn(25, 210)
            val g = ((gSum / count) * 0.72).toInt().coerceIn(25, 210)
            val b = ((bSum / count) * 0.72).toInt().coerceIn(25, 210)
            Color.rgb(r, g, b)
        } catch (_: Exception) {
            defaultAccentColor
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        try {
            bgExecutor.shutdownNow()
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
            unregisterReceiver(actionReceiver)
            mediaSession?.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}