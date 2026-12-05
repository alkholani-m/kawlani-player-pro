package com.alkawlani.kawlani_player

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val bgAudioChannelName = "com.alkawlani.kawlani_player/background_audio"
    private val channelId = "kawlani_bg_audio_channel"
    private val notificationId = 7071

    private var methodChannel: MethodChannel? = null
    private var currentTitle: String = "KAWLANI Audio"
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
                    // التبديل بين التكرار والمواصلة التلقائية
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

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, bgAudioChannelName)
        methodChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startBackgroundAudio", "updateNotification" -> {
                        val args = call.arguments as? Map<*, *>
                        currentTitle = (args?.get("title") as? String) ?: "KAWLANI Audio"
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
        val modeLabel = when {
            isLooping -> "Loop 1"
            autoContinue -> "Auto Next"
            else -> "Stop After"
        }

        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(currentTitle)
            .setContentText("KAWLANI Player • $modeLabel")
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(android.R.drawable.ic_media_previous, "Prev", pendingAction(ACTION_PREV, 1))
            .addAction(
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "Pause" else "Play",
                pendingAction(ACTION_TOGGLE_PLAY, 2)
            )
            .addAction(android.R.drawable.ic_media_next, "Next", pendingAction(ACTION_NEXT, 3))
            .addAction(android.R.drawable.ic_menu_rotate, modeLabel, pendingAction(ACTION_CYCLE_MODE, 4))
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "× Close", pendingAction(ACTION_CLOSE, 5))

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