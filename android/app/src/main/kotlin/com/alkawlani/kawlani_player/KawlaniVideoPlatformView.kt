package com.alkawlani.kawlani_player

import android.content.Context
import android.graphics.Color
import android.view.SurfaceView
import android.view.View
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.platform.PlatformView

@OptIn(UnstableApi::class)
class KawlaniVideoPlatformView(context: Context) : PlatformView {
    private val aspectFrame: AspectRatioFrameLayout?
    private val playerView: PlayerView = PlayerView(context).apply {
        useController = false
        isClickable = false
        isFocusable = false
        setOnTouchListener { _, _ -> false }
        setShutterBackgroundColor(Color.BLACK)
        setKeepContentOnPlayerReset(true)
        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        player = KawlaniExoEngine.getOrCreatePlayer(context)
        (videoSurfaceView as? SurfaceView)?.apply {
            setZOrderOnTop(false)
            setZOrderMediaOverlay(false)
        }
    }

    init {
        activeView = this
        aspectFrame = playerView.findViewById(androidx.media3.ui.R.id.exo_content_frame)
    }

    fun rebindPlayer(newPlayer: ExoPlayer) {
        playerView.player = newPlayer
    }

    fun presetAspectRatio(width: Int, height: Int) {
        if (width > 0 && height > 0) {
            aspectFrame?.setAspectRatio(width.toFloat() / height.toFloat())
        }
    }

    fun setFitMode(mode: String) {
        playerView.resizeMode = when (mode) {
            "cover" -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
            "fill" -> AspectRatioFrameLayout.RESIZE_MODE_FILL
            else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
        }
    }

    override fun getView(): View = playerView

    override fun dispose() {
        if (activeView === this) {
            activeView = null
        }
        playerView.player = null
    }

    companion object {
        var activeView: KawlaniVideoPlatformView? = null
    }
}