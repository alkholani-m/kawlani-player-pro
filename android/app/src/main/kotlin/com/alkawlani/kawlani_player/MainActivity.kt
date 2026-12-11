package com.alkawlani.kawlani_player

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Rational
import android.view.WindowManager
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        const val ACTION_PIP_PREV = "com.alkawlani.kawlani_player.PIP_PREV"
        const val ACTION_PIP_PLAY_PAUSE = "com.alkawlani.kawlani_player.PIP_PLAY_PAUSE"
        const val ACTION_PIP_NEXT = "com.alkawlani.kawlani_player.PIP_NEXT"
    }

    private val bgAudioChannelName = "com.alkawlani.kawlani_player/background_audio"
    private val pipChannelName = "com.alkawlani.kawlani_player/pip"
    private val shareChannelName = "com.alkawlani.kawlani_player/share"
    private val updaterChannelName = "com.alkawlani.kawlani_player/updater"
    private val volumeChannelName = "com.alkawlani.kawlani_player/system_volume"
    private val brightnessChannelName = "com.alkawlani.kawlani_player/brightness"
    private val externalMediaChannelName = "com.alkawlani.kawlani_player/external_media"
    private val windowModeChannelName = "com.alkawlani.kawlani_player/window_mode"
    private val exoChannelName = "com.alkawlani.kawlani_player/exo_player"

    private var methodChannel: MethodChannel? = null
    private var pipChannel: MethodChannel? = null
    private var volumeChannel: MethodChannel? = null
    private var externalMediaChannel: MethodChannel? = null
    private var exoChannel: MethodChannel? = null
    private var pendingExternalMedia: Map<String, Any>? = null

    private val thumbExecutor = Executors.newFixedThreadPool(2)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
        WindowCompat.setDecorFitsSystemWindows(window, false)
    }

    private fun setNativeImmersive(enabled: Boolean) {
        runOnUiThread {
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            if (enabled) {
                controller.systemBarsBehavior =
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.hide(WindowInsetsCompat.Type.systemBars())
            } else {
                controller.show(WindowInsetsCompat.Type.systemBars())
            }
        }
    }

    private val pipActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_PIP_PREV -> {
                    runOnUiThread {
                        pipChannel?.invokeMethod("onPipPrevious", null)
                    }
                }
                ACTION_PIP_PLAY_PAUSE -> {
                    KawlaniExoEngine.togglePlayPause()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode) {
                        updatePipParams(KawlaniExoEngine.isPlaying())
                    }
                }
                ACTION_PIP_NEXT -> {
                    runOnUiThread {
                        pipChannel?.invokeMethod("onPipNext", null)
                    }
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun buildPipParams(isPlaying: Boolean, aspectW: Int = 16, aspectH: Int = 9): PictureInPictureParams {
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

        val prevIntent = PendingIntent.getBroadcast(
            this, 101, Intent(ACTION_PIP_PREV).setPackage(packageName), flags
        )
        val playPauseIntent = PendingIntent.getBroadcast(
            this, 102, Intent(ACTION_PIP_PLAY_PAUSE).setPackage(packageName), flags
        )
        val nextIntent = PendingIntent.getBroadcast(
            this, 103, Intent(ACTION_PIP_NEXT).setPackage(packageName), flags
        )

        val prevAction = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_media_previous),
            "Previous",
            "Previous Video",
            prevIntent
        )
        val playPauseAction = RemoteAction(
            Icon.createWithResource(
                this,
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
            ),
            if (isPlaying) "Pause" else "Play",
            if (isPlaying) "Pause Video" else "Play Video",
            playPauseIntent
        )
        val nextAction = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_media_next),
            "Next",
            "Next Video",
            nextIntent
        )

        val safeW = if (aspectW > 0) aspectW else 16
        val safeH = if (aspectH > 0) aspectH else 9
        val ratioValue = safeW.toFloat() / safeH.toFloat()
        val clampedRatio = when {
            ratioValue < 0.45f -> Rational(9, 20)
            ratioValue > 2.35f -> Rational(21, 9)
            else -> Rational(safeW, safeH)
        }

        return PictureInPictureParams.Builder()
            .setAspectRatio(clampedRatio)
            .setActions(listOf(prevAction, playPauseAction, nextAction))
            .build()
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun updatePipParams(isPlaying: Boolean) {
        try {
            setPictureInPictureParams(buildPipParams(isPlaying))
        } catch (_: Exception) {}
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }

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

    private fun extractIncomingIntentMedia(intent: Intent?): Map<String, Any>? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val uri: Uri = intent.data ?: return null
        val mimeType = intent.type ?: contentResolver.getType(uri) ?: ""
        val isAudio = mimeType.startsWith("audio/")

        if (uri.scheme == "file") {
            val path = uri.path ?: return null
            val file = File(path)
            if (!file.exists()) return null
            return mapOf(
                "path" to file.absolutePath,
                "title" to file.name,
                "isAudio" to (isAudio || isAudioExtension(file.name))
            )
        }

        if (uri.scheme == "content") {
            return try {
                var displayName = "External Media"
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (cursor.moveToFirst() && nameIndex >= 0) {
                        displayName = cursor.getString(nameIndex) ?: displayName
                    }
                }
                val safeName = displayName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                val cacheDir = File(cacheDir, "external_open").apply { mkdirs() }
                cacheDir.listFiles()?.forEach { old ->
                    if (System.currentTimeMillis() - old.lastModified() > 24 * 60 * 60 * 1000L) {
                        old.delete()
                    }
                }
                val outFile = File(cacheDir, "${System.currentTimeMillis()}_$safeName")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                }
                if (outFile.exists() && outFile.length() > 0) {
                    mapOf(
                        "path" to outFile.absolutePath,
                        "title" to displayName,
                        "isAudio" to (isAudio || isAudioExtension(displayName))
                    )
                } else null
            } catch (_: Exception) {
                null
            }
        }
        return null
    }

    private fun isAudioExtension(name: String): Boolean {
        val lower = name.lowercase()
        return lower.endsWith(".mp3") || lower.endsWith(".m4a") ||
            lower.endsWith(".wav") || lower.endsWith(".aac") ||
            lower.endsWith(".ogg") || lower.endsWith(".flac") ||
            lower.endsWith(".opus")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val media = extractIncomingIntentMedia(intent)
        if (media != null) {
            pendingExternalMedia = media
            externalMediaChannel?.invokeMethod("onExternalMediaOpened", media)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerVolumeReceiver()
        registerPipReceiver()

        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory("kawlani_exo_surface", KawlaniVideoViewFactory())

        KawlaniExoEngine.getOrCreatePlayer(this)
        KawlaniExoEngine.onPlaybackStateChangedCallback = { playing ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode) {
                runOnUiThread {
                    updatePipParams(playing)
                }
            }
        }

        exoChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, exoChannelName)
        KawlaniExoEngine.attachChannel(exoChannel!!)
        exoChannel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "setPlaylistAndPlay" -> {
                        val args = call.arguments as Map<*, *>
                        val rawPaths = (args["paths"] as? List<*>)?.mapNotNull { it as? String } ?: emptyList()
                        val startIndex = (args["startIndex"] as? Number)?.toInt() ?: 0
                        val resumeMs = (args["resumeMs"] as? Number)?.toLong() ?: 0L
                        val presetW = (args["width"] as? Number)?.toInt() ?: 0
                        val presetH = (args["height"] as? Number)?.toInt() ?: 0
                        if (presetW > 0 && presetH > 0) {
                            KawlaniVideoPlatformView.activeView?.presetAspectRatio(presetW, presetH)
                        }
                        KawlaniExoEngine.setPlaylistAndPlay(this, rawPaths, startIndex, resumeMs)
                        result.success(true)
                    }
                    "seekToIndex" -> {
                        val args = call.arguments as Map<*, *>
                        val index = (args["index"] as? Number)?.toInt() ?: 0
                        val resumeMs = (args["resumeMs"] as? Number)?.toLong() ?: 0L
                        KawlaniExoEngine.seekToIndex(index, resumeMs)
                        result.success(true)
                    }
                    "play" -> {
                        KawlaniExoEngine.play()
                        result.success(true)
                    }
                    "pause" -> {
                        KawlaniExoEngine.pause()
                        result.success(true)
                    }
                    "seekTo" -> {
                        val ms = (call.arguments as? Number)?.toLong() ?: 0L
                        KawlaniExoEngine.seekTo(ms)
                        result.success(true)
                    }
                    "setFastSeekMode" -> {
                        val fast = (call.arguments as? Boolean) ?: false
                        KawlaniExoEngine.setFastSeekMode(fast)
                        result.success(true)
                    }
                    "setSpeed" -> {
                        val speed = (call.arguments as? Number)?.toFloat() ?: 1.0f
                        KawlaniExoEngine.setSpeed(speed)
                        result.success(true)
                    }
                    "setRepeatOne" -> {
                        val loop = (call.arguments as? Boolean) ?: false
                        KawlaniExoEngine.setRepeatOne(loop)
                        result.success(true)
                    }
                    "setVolumeBoost" -> {
                        val percent = (call.arguments as? Number)?.toDouble() ?: 100.0
                        KawlaniExoEngine.setVolumeBoost(percent)
                        result.success(true)
                    }
                    "setEqPreset" -> {
                        val preset = (call.arguments as? String) ?: "normal"
                        KawlaniExoEngine.applyEqPreset(preset)
                        result.success(true)
                    }
                    "setFitMode" -> {
                        val mode = (call.arguments as? String) ?: "contain"
                        KawlaniVideoPlatformView.activeView?.setFitMode(mode)
                        result.success(true)
                    }
                    "setDecoderMode" -> {
                        val mode = (call.arguments as? String) ?: "HW+"
                        KawlaniExoEngine.switchDecoderMode(this, mode)
                        result.success(true)
                    }
                    "extractMidThumbnail" -> {
                        val path = call.arguments as? String
                        if (path.isNullOrEmpty()) {
                            result.success(null)
                        } else {
                            thumbExecutor.execute {
                                val bytes = KawlaniExoEngine.extractMediaThumbnailBytes(this, path)
                                runOnUiThread {
                                    result.success(bytes)
                                }
                            }
                        }
                    }
                    "getPositionMs" -> {
                        result.success(KawlaniExoEngine.getCurrentPositionMs())
                    }
                    "getDurationMs" -> {
                        result.success(KawlaniExoEngine.getDurationMs())
                    }
                    "isPlaying" -> {
                        result.success(KawlaniExoEngine.isPlaying())
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("EXO_NATIVE_ERROR", e.message, null)
            }
        }

        pendingExternalMedia = extractIncomingIntentMedia(intent)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, windowModeChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setImmersive" -> {
                        val enabled = (call.arguments as? Boolean) ?: false
                        setNativeImmersive(enabled)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, brightnessChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getBrightness" -> {
                        val current = window.attributes.screenBrightness
                        result.success(if (current < 0f) 0.5 else current.toDouble())
                    }
                    "setBrightness" -> {
                        val level = (call.arguments as? Number)?.toFloat()?.coerceIn(0.02f, 1.0f) ?: 0.5f
                        runOnUiThread {
                            val params = window.attributes
                            params.screenBrightness = level
                            window.attributes = params
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        externalMediaChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, externalMediaChannelName)
        externalMediaChannel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialExternalMedia") {
                val data = pendingExternalMedia
                pendingExternalMedia = null
                result.success(data)
            } else {
                result.notImplemented()
            }
        }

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

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pipChannelName)
        pipChannel?.setMethodCallHandler { call, result ->
            if (call.method == "enterPip") {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val args = call.arguments as? Map<*, *>
                        val w = (args?.get("width") as? Number)?.toInt() ?: 16
                        val h = (args?.get("height") as? Number)?.toInt() ?: 9
                        val params = buildPipParams(KawlaniExoEngine.isPlaying(), w, h)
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
        ContextCompat.registerReceiver(
            this,
            systemVolumeReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    private fun registerPipReceiver() {
        val filter = IntentFilter().apply {
            addAction(ACTION_PIP_PREV)
            addAction(ACTION_PIP_PLAY_PAUSE)
            addAction(ACTION_PIP_NEXT)
        }
        ContextCompat.registerReceiver(
            this,
            pipActionReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onDestroy() {
        try {
            thumbExecutor.shutdownNow()
            KawlaniExoEngine.onPlaybackStateChangedCallback = null
            KawlaniMediaService.onMediaCommand = null
            KawlaniExoEngine.release()
            unregisterReceiver(systemVolumeReceiver)
            unregisterReceiver(pipActionReceiver)
        } catch (_: Exception) {}
        super.onDestroy()
    }
}