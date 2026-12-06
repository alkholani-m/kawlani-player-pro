package com.alkawlani.kawlani_player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.Color
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.MediaMetadataRetriever
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.util.Rational
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val bgAudioChannelName = "com.alkawlani.kawlani_player/background_audio"
    private val pipChannelName = "com.alkawlani.kawlani_player/pip"
    private val shareChannelName = "com.alkawlani.kawlani_player/share"
    private val updaterChannelName = "com.alkawlani.kawlani_player/updater"
    private val volumeChannelName = "com.alkawlani.kawlani_player/system_volume"
    private val channelId = "kawlani_bg_audio_channel"
    private val notificationId = 7071

    private var methodChannel: MethodChannel? = null
    private var volumeChannel: MethodChannel? = null
    private var mediaSession: MediaSession? = null
    private var currentTitle: String = "KAWLANI Player"
    private var currentPath: String? = null
    private var currentThumb: Bitmap? = null
    private var dominantColor: Int = 0xFF10B981.toInt()
    private var isLooping: Boolean = false
    private var autoContinue: Boolean = true
    private var isPlaying: Boolean = true

    companion object {
        const val ACTION_PREV = "com.alkawlani.kawlani_player.BG_PREV"
        const val ACTION_TOGGLE_PLAY = "com.alkawlani.kawlani_player.BG_TOGGLE_PLAY"
        const val ACTION_NEXT = "com.alkawlani.kawlani_player.BG_NEXT"
        const val ACTION_CYCLE_MODE = "com.alkawlani.kawlani_player.BG_CYCLE_MODE"
        const val ACTION_CLOSE = "com.alkawlani.kawlani_player.BG_CLOSE"
        const val ACTION_VOLUME_CHANGED = "android.media.VOLUME_CHANGED_ACTION"
    }

    private val mediaActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_PREV -> {
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationPrevious", null)
                    }
                }
                ACTION_TOGGLE_PLAY -> {
                    isPlaying = !isPlaying
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationTogglePlay", isPlaying)
                    }
                    showMediaNotification()
                }
                ACTION_NEXT -> {
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationNext", null)
                    }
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
                    runOnUiThread {
                        methodChannel?.invokeMethod(
                            "onNotificationModeChanged",
                            mapOf("loop" to isLooping, "autoContinue" to autoContinue)
                        )
                    }
                    showMediaNotification()
                }
                ACTION_CLOSE -> {
                    isPlaying = false
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationClose", null)
                    }
                    cancelMediaNotification()
                }
                ACTION_VOLUME_CHANGED -> {
                    val percent = getSystemMusicVolumePercent()
                    runOnUiThread {
                        volumeChannel?.invokeMethod("onSystemVolumeChanged", percent)
                    }
                }
            }
        }
    }

    private fun getSystemMusicVolumePercent(): Double {
        return try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val current = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
            val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            ((current.toDouble() / max.toDouble()) * 100.0).coerceIn(0.0, 100.0)
        } catch (_: Exception) {
            100.0
        }
    }

    private fun setSystemMusicVolumePercent(percent: Double) {
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            val clamped = percent.coerceIn(0.0, 100.0)
            val targetIndex = ((clamped / 100.0) * max).roundToInt().coerceIn(0, max)
            audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, targetIndex, 0)
        } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannel()
        initMediaSession()
        registerMediaReceiver()

        volumeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, volumeChannelName)
        volumeChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getSystemVolume" -> {
                    result.success(getSystemMusicVolumePercent())
                }
                "setSystemVolume" -> {
                    val percent = (call.argument<Number>("percent")?.toDouble()) ?: 100.0
                    setSystemMusicVolumePercent(percent)
                    result.success(getSystemMusicVolumePercent())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    try {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_APK_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        val apkFile = File(path)
                        if (!apkFile.exists()) {
                            result.error("APK_NOT_FOUND", "APK file not found", null)
                            return@setMethodCallHandler
                        }
                        val apkUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            apkFile
                        )
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_APK_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "shareFile") {
                    try {
                        val args = call.arguments as? Map<*, *>
                        val path = args?.get("path") as? String
                        val title = (args?.get("title") as? String) ?: "Share Media"
                        if (path.isNullOrEmpty()) {
                            result.error("SHARE_INVALID_PATH", "Empty file path", null)
                            return@setMethodCallHandler
                        }
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("SHARE_NOT_FOUND", "File does not exist", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file
                        )
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "*/*"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            putExtra(Intent.EXTRA_SUBJECT, title)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(shareIntent, title))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SHARE_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pipChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "enterPip") {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(16, 9))
                                .build()
                            enterPictureInPictureMode(params)
                            result.success(true)
                        } else {
                            result.error("PIP_UNSUPPORTED", "Android 8.0+ required for PiP", null)
                        }
                    } catch (e: Exception) {
                        result.error("PIP_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, bgAudioChannelName)
        methodChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startBackgroundAudio", "updateNotification" -> {
                        val args = call.arguments as? Map<*, *>
                        currentTitle = (args?.get("title") as? String) ?: "KAWLANI Player"
                        val colorNum = args?.get("accentColor") as? Number
                        if (colorNum != null && currentThumb == null) {
                            dominantColor = colorNum.toInt()
                        }
                        val newPath = args?.get("path") as? String
                        if (!newPath.isNullOrEmpty() && newPath != currentPath) {
                            currentPath = newPath
                            currentThumb = extractVideoThumbnail(newPath)
                            currentThumb?.let { bmp ->
                                dominantColor = extractDominantColor(bmp)
                            }
                        }
                        isLooping = (args?.get("loop") as? Boolean) ?: isLooping
                        autoContinue = (args?.get("autoContinue") as? Boolean) ?: autoContinue
                        isPlaying = (args?.get("isPlaying") as? Boolean) ?: true
                        showMediaNotification()
                        result.success(true)
                    }
                    "stopBackgroundAudio" -> {
                        cancelMediaNotification()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("BG_AUDIO_NATIVE_ERROR", e.message, null)
            }
        }
    }

    private fun initMediaSession() {
        mediaSession = MediaSession(this, "KawlaniPlayerSession").apply {
            isActive = true
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    isPlaying = true
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationTogglePlay", true)
                    }
                    showMediaNotification()
                }

                override fun onPause() {
                    isPlaying = false
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationTogglePlay", false)
                    }
                    showMediaNotification()
                }

                override fun onSkipToNext() {
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationNext", null)
                    }
                }

                override fun onSkipToPrevious() {
                    runOnUiThread {
                        methodChannel?.invokeMethod("onNotificationPrevious", null)
                    }
                }
            })
        }
    }

    private fun extractVideoThumbnail(path: String): Bitmap? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            retriever.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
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
            if (count == 0L) return dominantColor
            val r = ((rSum / count) * 0.72).toInt().coerceIn(25, 210)
            val g = ((gSum / count) * 0.72).toInt().coerceIn(25, 210)
            val b = ((bSum / count) * 0.72).toInt().coerceIn(25, 210)
            Color.rgb(r, g, b)
        } catch (_: Exception) {
            dominantColor
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "KAWLANI Background Media",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Media playback controls for KAWLANI Player"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun registerMediaReceiver() {
        val filter = IntentFilter().apply {
            addAction(ACTION_PREV)
            addAction(ACTION_TOGGLE_PLAY)
            addAction(ACTION_NEXT)
            addAction(ACTION_CYCLE_MODE)
            addAction(ACTION_CLOSE)
            addAction(ACTION_VOLUME_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(mediaActionReceiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(mediaActionReceiver, filter)
        }
    }

    private fun pendingAction(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(action).setPackage(packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getBroadcast(this, requestCode, intent, flags)
    }

    private fun showMediaNotification() {
        val openAppIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentPending = if (openAppIntent != null) {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            PendingIntent.getActivity(this, 0, openAppIntent, flags)
        } else null

        val modeSymbol = when {
            isLooping -> "🔁"
            autoContinue -> "⏭"
            else -> "⏹"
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
            .putString(MediaMetadata.METADATA_KEY_ARTIST, "KAWLANI Player")
        if (currentThumb != null) {
            metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, currentThumb)
        }
        mediaSession?.setMetadata(metaBuilder.build())

        val mediaStyle = Notification.MediaStyle()
            .setMediaSession(mediaSession?.sessionToken)
            .setShowActionsInCompactView(0, 1, 2, 3)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText("KAWLANI Player")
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
                    "⏮",
                    pendingAction(ACTION_PREV, 1)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    if (isPlaying) "⏸" else "▶",
                    pendingAction(ACTION_TOGGLE_PLAY, 2)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_next,
                    "⏭",
                    pendingAction(ACTION_NEXT, 3)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_rotate,
                    modeSymbol,
                    pendingAction(ACTION_CYCLE_MODE, 4)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "✕",
                    pendingAction(ACTION_CLOSE, 5)
                ).build()
            )

        if (currentThumb != null) {
            builder.setLargeIcon(currentThumb)
        }

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(notificationId, builder.build())
    }

    private fun cancelMediaNotification() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(notificationId)
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(mediaActionReceiver)
            mediaSession?.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}