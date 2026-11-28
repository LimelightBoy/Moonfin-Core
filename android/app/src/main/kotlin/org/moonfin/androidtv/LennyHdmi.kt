package org.moonfin.androidtv

import android.content.Context
import android.media.tv.TvContract
import android.media.tv.TvInputInfo
import android.media.tv.TvInputManager
import android.media.tv.TvView
import android.os.Build
import android.view.View
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Lenny: the TV's own inputs (HDMI and so on) shown inside the app, for
 * split screen with a console or PC. Whether the TV lets an app show them is
 * up to its maker, so every step reports back what happened.
 */
object LennyHdmi {
    const val VIEW_TYPE = "lenny/hdmi_view"
    const val CHANNEL = "lenny/hdmi"

    fun inputs(context: Context): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return emptyList()
        val manager = context.getSystemService(Context.TV_INPUT_SERVICE)
            as? TvInputManager ?: return emptyList()
        return manager.tvInputList.map { info ->
            mapOf(
                "id" to info.id,
                "label" to (info.loadLabel(context)?.toString() ?: info.id),
                "passthrough" to info.isPassthroughInput,
                "type" to when (info.type) {
                    TvInputInfo.TYPE_HDMI -> "HDMI"
                    TvInputInfo.TYPE_COMPONENT -> "Component"
                    TvInputInfo.TYPE_COMPOSITE -> "Composite"
                    TvInputInfo.TYPE_TUNER -> "Tuner"
                    TvInputInfo.TYPE_DISPLAY_PORT -> "DisplayPort"
                    else -> "Other"
                },
            )
        }
    }

    class Factory(private val messenger: BinaryMessenger) :
        PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            val params = args as? Map<*, *>
            val volume = (params?.get("volume") as? Number)?.toFloat() ?: 1f
            return HdmiView(context, viewId, params?.get("inputId") as? String, messenger, volume)
        }
    }

    private class HdmiView(
        context: Context,
        private val viewId: Int,
        inputId: String?,
        messenger: BinaryMessenger,
        volume: Float,
    ) : PlatformView {
        private val channel = MethodChannel(messenger, CHANNEL)
        private val tvView = TvView(context).apply {
            // Lenny keeps the remote; the input is only ever watched.
            isFocusable = false
            isFocusableInTouchMode = false
        }
        private val viewChannel = MethodChannel(messenger, "$CHANNEL/$viewId").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "setVolume" -> {
                        val v = (call.argument<Number>("volume") ?: 1).toFloat()
                        try {
                            tvView.setStreamVolume(v)
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        private fun report(state: String, detail: Any? = null) {
            tvView.post {
                channel.invokeMethod(
                    "status",
                    mapOf("viewId" to viewId, "state" to state, "detail" to detail?.toString()),
                )
            }
        }

        init {
            tvView.setCallback(object : TvView.TvInputCallback() {
                override fun onConnectionFailed(inputId: String) =
                    report("connectionFailed", inputId)

                override fun onDisconnected(inputId: String) =
                    report("disconnected", inputId)

                override fun onVideoAvailable(inputId: String) =
                    report("videoAvailable")

                override fun onVideoUnavailable(inputId: String, reason: Int) =
                    report(
                        "videoUnavailable",
                        when (reason) {
                            TvInputManager.VIDEO_UNAVAILABLE_REASON_TUNING -> "tuning"
                            TvInputManager.VIDEO_UNAVAILABLE_REASON_WEAK_SIGNAL -> "no signal"
                            TvInputManager.VIDEO_UNAVAILABLE_REASON_BUFFERING -> "buffering"
                            TvInputManager.VIDEO_UNAVAILABLE_REASON_AUDIO_ONLY -> "audio only"
                            else -> "reason $reason"
                        },
                    )

                override fun onContentBlocked(inputId: String, rating: android.media.tv.TvContentRating) =
                    report("blocked", rating.flattenToString())
            })
            if (inputId == null) {
                report("error", "No input picked")
            } else {
                try {
                    tvView.tune(inputId, TvContract.buildChannelUriForPassthroughInput(inputId))
                    tvView.setStreamVolume(volume)
                    report("tuning", inputId)
                } catch (e: Exception) {
                    report("error", e.message ?: e.javaClass.simpleName)
                }
            }
        }

        override fun getView(): View = tvView

        override fun dispose() {
            viewChannel.setMethodCallHandler(null)
            try {
                tvView.reset()
            } catch (_: Exception) {
            }
        }
    }
}
