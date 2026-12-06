package com.alkawlani.kawlani_player

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.util.Rational
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val bgAudioChannelName = "com.alkawlani.kawlani_player/background_audio"
    private val pipChannelName = "com.alkawlani.kawlani_player/pip"
    private val channelId = "kawlani_bg_audio_channel"
    private val notificationId = 7071

    private var methodChannel: MethodChannel? = null
    private var currentTitle: String = "KAWLANI Player"
    private var currentPath: String? = null
    private var currentThumb: Bitmap? = null
    private var accentColor: Int = 0xFF10B981.toInt()
    private var isLooping: Boolean = false
    private var autoContinue: Boolean = true
    private var isPlaying: Boolean = true

    companion object {
        const val ACTION_PREV = "com.alkawlani.kawlani_player.BG_PREV"
        const val ACTION_TOGGLE_PLAY = "com.alkawlani.kawlani_player.BG_TOGGLE_PLAY"
        const val ACTION_NEXT = "com.alkawlani.kawlani_player.BG_NEXT"
        const val ACTION_CYCLE_MODE = "com.alkawlani.kawlani_player.BG_CYCLE_MODE"
        const val ACTION_CLOSE = "com.alkawlani.kawlani_player.BG_CLOSE"
    }

    private val mediaActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_PREV -> {
                    methodChannel?.invokeMethod("onNotificationPrevious", null)
                }
                ACTION_TOGGLE_PLAY -> {
                    isPlaying = !isPlaying
                    methodChannel?.invokeMethod("onNotificationTogglePlay", isPlaying)
                    showMediaNotification()
                }
                ACTION_NEXT -> {
                    methodChannel?.invokeMethod("onNotificationNext", null)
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
                    methodChannel?.invokeMethod(
                        "onNotificationModeChanged",
                        mapOf("loop" to isLooping, "autoContinue" to autoContinue)
                    )
                    showMediaNotification()
                }
                ACTION_CLOSE -> {
                    isPlaying = false
                    methodChannel?.invokeMethod("onNotificationClose", null)
                    cancelMediaNotification()
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannel()
        registerMediaReceiver()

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
                        val newPath = args?.get("path") as? String
                        if (!newPath.isNullOrEmpty() && newPath != currentPath) {
                            currentPath = newPath
                            currentThumb = extractVideoThumbnail(newPath)
                        }
                        val colorNum = args?.get("accentColor") as? Number
                        if (colorNum != null) {
                            accentColor = colorNum.toInt()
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

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "KAWLANI Background Audio",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Background playback controls for KAWLANI Player"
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
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(mediaActionReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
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

        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(currentTitle)
            .setContentText("KAWLANI Player")
            .setContentIntent(contentPending)
            .setColor(accentColor)
            .setColorized(true)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(android.R.drawable.ic_media_previous, "⏮", pendingAction(ACTION_PREV, 1))
            .addAction(
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "⏸" else "▶",
                pendingAction(ACTION_TOGGLE_PLAY, 2)
            )
            .addAction(android.R.drawable.ic_media_next, "⏭", pendingAction(ACTION_NEXT, 3))
            .addAction(android.R.drawable.ic_menu_rotate, modeSymbol, pendingAction(ACTION_CYCLE_MODE, 4))
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "✕", pendingAction(ACTION_CLOSE, 5))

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
        } catch (_: Exception) {}
        super.onDestroy()
    }
}