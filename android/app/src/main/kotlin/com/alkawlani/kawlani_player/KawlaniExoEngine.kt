package com.alkawlani.kawlani_player

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.audiofx.LoudnessEnhancer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

@OptIn(UnstableApi::class)
object KawlaniExoEngine {
    private var exoPlayer: ExoPlayer? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null
    private var eventChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var progressRunnable: Runnable? = null
    private var completedDispatchedForCurrentItem = false
    private var currentDecoderMode: String = "HW+" // HW, HW+, SW
    private var currentVolumeBoostPercent: Double = 100.0

    var onPlaybackStateChangedCallback: ((Boolean) -> Unit)? = null

    fun attachChannel(channel: MethodChannel) {
        eventChannel = channel
    }

    private fun buildRenderersFactory(context: Context, mode: String): DefaultRenderersFactory {
        val factory = DefaultRenderersFactory(context.applicationContext)
        return when (mode) {
            "HW" -> factory
                .setEnableDecoderFallback(false)
                .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_OFF)
            "SW" -> factory
                .setEnableDecoderFallback(true)
                .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
            else -> factory // HW+ Hybrid
                .setEnableDecoderFallback(true)
                .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER)
        }
    }

    fun getOrCreatePlayer(context: Context): ExoPlayer {
        exoPlayer?.let { return it }

        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                12_000,
                45_000,
                120,
                800
            )
            .build()

        val renderersFactory = buildRenderersFactory(context, currentDecoderMode)

        val audioAttributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
            .build()

        val player = ExoPlayer.Builder(context.applicationContext, renderersFactory)
            .setLoadControl(loadControl)
            .setAudioAttributes(audioAttributes, true)
            .setSeekBackIncrementMs(10_000)
            .setSeekForwardIncrementMs(10_000)
            .build().apply {
                videoScalingMode = C.VIDEO_SCALING_MODE_SCALE_TO_FIT
                repeatMode = Player.REPEAT_MODE_OFF
                playWhenReady = true
            }

        attachListeners(player)
        exoPlayer = player
        startProgressTicker()
        return player
    }

    private fun attachListeners(player: ExoPlayer) {
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                emitState()
                if (playbackState == Player.STATE_ENDED && !completedDispatchedForCurrentItem) {
                    completedDispatchedForCurrentItem = true
                    eventChannel?.invokeMethod("onExoCompleted", null)
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                emitState()
                onPlaybackStateChangedCallback?.invoke(isPlaying)
            }

            override fun onVideoSizeChanged(videoSize: VideoSize) {
                if (videoSize.width > 0 && videoSize.height > 0) {
                    eventChannel?.invokeMethod(
                        "onExoVideoSize",
                        mapOf(
                            "width" to videoSize.width,
                            "height" to videoSize.height
                        )
                    )
                }
            }

            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                completedDispatchedForCurrentItem = false
                eventChannel?.invokeMethod(
                    "onExoIndexChanged",
                    player.currentMediaItemIndex
                )
                emitState()
            }

            override fun onPlayerError(error: PlaybackException) {
                eventChannel?.invokeMethod(
                    "onExoError",
                    error.message ?: "ExoPlayer playback error"
                )
            }

            override fun onAudioSessionIdChanged(audioSessionId: Int) {
                setupLoudnessEnhancer(audioSessionId)
            }
        })
    }

    /// تبديل وضع فك التشفير (HW / HW+ / SW) مع الحفاظ على موضع التشغيل الحالي وتعزيز الصوت
    fun switchDecoderMode(context: Context, mode: String) {
        if (currentDecoderMode == mode && exoPlayer != null) return
        currentDecoderMode = mode

        val oldPlayer = exoPlayer ?: return
        val currentItem = oldPlayer.currentMediaItem
        val posMs = oldPlayer.currentPosition.coerceAtLeast(0L)
        val wasPlaying = oldPlayer.isPlaying
        val speed = oldPlayer.playbackParameters.speed
        val repeat = oldPlayer.repeatMode

        oldPlayer.release()
        exoPlayer = null

        val newPlayer = getOrCreatePlayer(context)
        KawlaniVideoPlatformView.activeView?.rebindPlayer(newPlayer)
        setVolumeBoost(currentVolumeBoostPercent)

        if (currentItem != null) {
            newPlayer.setMediaItem(currentItem, posMs)
            newPlayer.playbackParameters = PlaybackParameters(speed)
            newPlayer.repeatMode = repeat
            newPlayer.prepare()
            newPlayer.playWhenReady = wasPlaying
        }
    }

    private fun setupLoudnessEnhancer(sessionId: Int) {
        if (sessionId == C.AUDIO_SESSION_ID_UNSET || sessionId <= 0) return
        try {
            loudnessEnhancer?.release()
            loudnessEnhancer = LoudnessEnhancer(sessionId).apply {
                enabled = true
                setTargetGain(0)
            }
            if (currentVolumeBoostPercent > 100.0) {
                setVolumeBoost(currentVolumeBoostPercent)
            }
        } catch (_: Exception) {}
    }

    fun setVolumeBoost(percent: Double) {
        currentVolumeBoostPercent = percent
        val player = exoPlayer ?: return
        if (percent <= 100.0) {
            player.volume = (percent / 100.0).toFloat().coerceIn(0f, 1f)
            try {
                loudnessEnhancer?.setTargetGain(0)
            } catch (_: Exception) {}
        } else {
            player.volume = 1.0f
            val extra = ((percent - 100.0).coerceIn(0.0, 30.0))
            val gainMb = (extra * 50.0).toInt()
            try {
                loudnessEnhancer?.enabled = true
                loudnessEnhancer?.setTargetGain(gainMb)
            } catch (_: Exception) {}
        }
    }

    fun setFastSeekMode(fast: Boolean) {
        exoPlayer?.setSeekParameters(
            if (fast) SeekParameters.CLOSEST_SYNC else SeekParameters.EXACT
        )
    }

    fun setPlaylistAndPlay(
        context: Context,
        paths: List<String>,
        startIndex: Int,
        resumeMs: Long
    ) {
        val player = getOrCreatePlayer(context)
        completedDispatchedForCurrentItem = false
        val items = paths.map { p ->
            val uri = if (p.startsWith("content://") || p.startsWith("http")) {
                Uri.parse(p)
            } else {
                Uri.fromFile(File(p))
            }
            MediaItem.fromUri(uri)
        }
        val safeIdx = startIndex.coerceIn(0, (items.size - 1).coerceAtLeast(0))
        player.setSeekParameters(SeekParameters.EXACT)
        player.setMediaItems(items, safeIdx, if (resumeMs > 1500L) resumeMs else C.TIME_UNSET)
        player.prepare()
        player.playWhenReady = true
    }

    fun seekToIndex(index: Int, resumeMs: Long = 0L) {
        val player = exoPlayer ?: return
        if (index in 0 until player.mediaItemCount) {
            completedDispatchedForCurrentItem = false
            player.seekTo(index, if (resumeMs > 1500L) resumeMs else 0L)
            player.playWhenReady = true
        }
    }

    fun play() {
        completedDispatchedForCurrentItem = false
        exoPlayer?.play()
    }

    fun pause() {
        exoPlayer?.pause()
    }

    fun togglePlayPause() {
        val p = exoPlayer ?: return
        if (p.isPlaying) {
            p.pause()
        } else {
            completedDispatchedForCurrentItem = false
            p.play()
        }
    }

    fun seekTo(ms: Long) {
        completedDispatchedForCurrentItem = false
        exoPlayer?.seekTo(ms.coerceAtLeast(0L))
        emitState()
    }

    fun setSpeed(speed: Float) {
        exoPlayer?.playbackParameters = PlaybackParameters(speed.coerceIn(0.25f, 4.0f))
    }

    fun setRepeatOne(loopOne: Boolean) {
        exoPlayer?.repeatMode = if (loopOne) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
    }

    fun getCurrentPositionMs(): Long = exoPlayer?.currentPosition ?: 0L
    fun getDurationMs(): Long = (exoPlayer?.duration ?: 0L).coerceAtLeast(0L)
    fun isPlaying(): Boolean = exoPlayer?.isPlaying == true

    /// استخراج صورة مصغرة من 30% من منتصف الفيديو، أو غلاف الألبوم لملفات الصوت
    fun extractMediaThumbnailBytes(context: Context, path: String): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            if (path.startsWith("content://")) {
                retriever.setDataSource(context, Uri.parse(path))
            } else {
                retriever.setDataSource(path)
            }

            // 1. إذا كان ملفاً صوتياً ويحتوي على غلاف ألبوم مدمج (Embedded Picture)
            val embeddedArt = retriever.embeddedPicture
            if (embeddedArt != null && embeddedArt.isNotEmpty()) {
                return embeddedArt
            }

            // 2. إذا كان فيديو، نأخذ إطاراً من 30% من المدة لتجنب الشاشة السوداء في البداية
            val durationMs = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_DURATION
            )?.toLongOrNull() ?: 0L

            val targetUs = when {
                durationMs > 4_000L -> (durationMs * 300L)
                durationMs > 1_000L -> (durationMs * 500L)
                else -> 500_000L
            }

            val rawBmp = retriever.getFrameAtTime(
                targetUs,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            ) ?: retriever.getFrameAtTime(0L) ?: return null

            val maxW = 360
            val scale = if (rawBmp.width > maxW) maxW.toFloat() / rawBmp.width.toFloat() else 1f
            val finalBmp = if (scale < 1f) {
                Bitmap.createScaledBitmap(
                    rawBmp,
                    (rawBmp.width * scale).toInt().coerceAtLeast(1),
                    (rawBmp.height * scale).toInt().coerceAtLeast(1),
                    true
                )
            } else {
                rawBmp
            }

            val stream = ByteArrayOutputStream()
            finalBmp.compress(Bitmap.CompressFormat.JPEG, 82, stream)
            if (finalBmp !== rawBmp) {
                finalBmp.recycle()
            }
            rawBmp.recycle()
            stream.toByteArray()
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }
    }

    private fun startProgressTicker() {
        progressRunnable?.let { mainHandler.removeCallbacks(it) }
        val r = object : Runnable {
            override fun run() {
                val p = exoPlayer
                if (p != null && p.isPlaying) {
                    emitState()
                }
                mainHandler.postDelayed(this, 200L)
            }
        }
        progressRunnable = r
        mainHandler.post(r)
    }

    private fun emitState() {
        val p = exoPlayer ?: return
        eventChannel?.invokeMethod(
            "onExoState",
            mapOf(
                "positionMs" to p.currentPosition.coerceAtLeast(0L),
                "durationMs" to p.duration.coerceAtLeast(0L),
                "isPlaying" to p.isPlaying,
                "index" to p.currentMediaItemIndex
            )
        )
    }

    fun release() {
        progressRunnable?.let { mainHandler.removeCallbacks(it) }
        try {
            loudnessEnhancer?.release()
        } catch (_: Exception) {}
        loudnessEnhancer = null
        exoPlayer?.release()
        exoPlayer = null
    }
}