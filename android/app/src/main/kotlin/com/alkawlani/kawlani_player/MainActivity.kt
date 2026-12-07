package com.alkawlani.kawlani_player

import android.app.PictureInPictureParams
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.util.Rational
import androidx.core.content.ContextCompat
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

    private var methodChannel: MethodChannel? = null
    private var volumeChannel: MethodChannel? = null

    private val systemVolumeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == "android.media.VOLUME_CHANGED_ACTION") {
                val percent = getSystemMusicVolumePercent()
                runOnUiThread {
                    volumeChannel?.invokeMethod("onSystemVolumeChanged", percent)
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
        registerVolumeReceiver()

        volumeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, volumeChannelName)
        volumeChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getSystemVolume" -> result.success(getSystemMusicVolumePercent())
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
                when (call.method) {
                    "shareFile" -> {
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
                    }
                    "shareMultipleFiles" -> {
                        try {
                            val args = call.arguments as? Map<*, *>
                            val rawPaths = args?.get("paths") as? List<*>
                            val title = (args?.get("title") as? String) ?: "Share Files"
                            val uris = ArrayList<Uri>()
                            rawPaths?.forEach { item ->
                                val p = item as? String
                                if (!p.isNullOrEmpty()) {
                                    val f = File(p)
                                    if (f.exists()) {
                                        uris.add(
                                            FileProvider.getUriForFile(
                                                this,
                                                "$packageName.fileprovider",
                                                f
                                            )
                                        )
                                    }
                                }
                            }
                            if (uris.isEmpty()) {
                                result.error("SHARE_EMPTY", "No valid files to share", null)
                                return@setMethodCallHandler
                            }
                            val shareIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                                type = "*/*"
                                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                                putExtra(Intent.EXTRA_SUBJECT, title)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, title))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_MULTI_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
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
        KawlaniMediaService.onMediaCommand = { method, args ->
            methodChannel?.invokeMethod(method, args)
        }

        methodChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startBackgroundAudio", "updateNotification" -> {
                        val args = call.arguments as? Map<*, *>
                        val serviceIntent = Intent(this, KawlaniMediaService::class.java).apply {
                            action = KawlaniMediaService.ACTION_START_OR_UPDATE
                            putExtra("title", (args?.get("title") as? String) ?: "KAWLANI Player")
                            putExtra("path", args?.get("path") as? String)
                            putExtra("loop", (args?.get("loop") as? Boolean) ?: false)
                            putExtra("autoContinue", (args?.get("autoContinue") as? Boolean) ?: true)
                            putExtra("isPlaying", (args?.get("isPlaying") as? Boolean) ?: true)
                            val colorNum = args?.get("accentColor") as? Number
                            if (colorNum != null) {
                                putExtra("accentColor", colorNum.toInt())
                            }
                        }
                        ContextCompat.startForegroundService(this, serviceIntent)
                        result.success(true)
                    }
                    "stopBackgroundAudio" -> {
                        val stopIntent = Intent(this, KawlaniMediaService::class.java).apply {
                            action = KawlaniMediaService.ACTION_STOP_SERVICE
                        }
                        startService(stopIntent)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("BG_AUDIO_NATIVE_ERROR", e.message, null)
            }
        }
    }

    private fun registerVolumeReceiver() {
        val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(systemVolumeReceiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(systemVolumeReceiver, filter)
        }
    }

    override fun onDestroy() {
        try {
            KawlaniMediaService.onMediaCommand = null
            unregisterReceiver(systemVolumeReceiver)
        } catch (_: Exception) {}
        super.onDestroy()
    }
}