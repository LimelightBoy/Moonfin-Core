package org.moonfin.androidtv.lenny

import android.app.Activity
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.Toast
import org.mozilla.geckoview.AllowOrDeny
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession
import org.mozilla.geckoview.GeckoSessionSettings
import org.mozilla.geckoview.GeckoView
import org.mozilla.geckoview.ScreenLength

/**
 * Lenny: a full browser on Mozilla's engine (GeckoView), used for CBS. Unlike
 * the system web view it plays protected (Widevine) video. The remote moves
 * an on-screen pointer; OK taps; Back goes back a page, then closes.
 */
class LennyGeckoActivity : Activity() {
    companion object {
        private var runtime: GeckoRuntime? = null

        fun runtime(context: Context): GeckoRuntime =
            runtime ?: GeckoRuntime.create(context.applicationContext).also { runtime = it }

        /** Null to load as it is, "" to drop, else the web page to load instead. */
        fun webVersionOf(link: String): String? {
            val uri = Uri.parse(link)
            val scheme = uri.scheme ?: return null
            fun fromApp(value: String): String? {
                val u = Uri.parse(value)
                if (u.scheme == "http" || u.scheme == "https") return value
                val host = u.host ?: return null
                if (!host.contains('.')) return null
                return Uri.Builder().scheme("https").encodedAuthority(host)
                    .encodedPath(u.encodedPath).encodedQuery(u.encodedQuery).build().toString()
            }
            when (scheme) {
                "http", "https" -> {
                    val host = uri.host ?: return null
                    val redirector = host == "smart.link" || host.endsWith(".smart.link") ||
                        host.endsWith("app.link") || host.endsWith("onelink.me") ||
                        host.endsWith("adj.st")
                    if (!redirector) return null
                    for (key in listOf("deeplink", "deep_link", "url", "link", "fallback_url")) {
                        val v = uri.getQueryParameter(key)
                        if (!v.isNullOrEmpty()) fromApp(v)?.let { return it }
                    }
                    return ""
                }
                "about", "data", "blob", "javascript", "moz-extension", "resource" -> return null
                "intent" -> {
                    val fallback = Regex("S\\.browser_fallback_url=([^;]+)").find(link)?.groupValues?.get(1)
                    if (fallback != null) return Uri.decode(fallback)
                    return ""
                }
                else -> return fromApp(link) ?: ""
            }
        }
    }

    private lateinit var geckoView: GeckoView
    private lateinit var session: GeckoSession
    private lateinit var pointer: PointerView
    private var canGoBack = false
    private var fullScreen = false
    private var px = 0f
    private var py = 0f
    private var lastMove = 0L
    private var speed = 1f

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val url = intent.getStringExtra("url") ?: "https://www.cbs.com/"

        val frame = FrameLayout(this)
        geckoView = GeckoView(this)
        frame.addView(geckoView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        pointer = PointerView(this)
        frame.addView(pointer, FrameLayout.LayoutParams(48, 48))
        setContentView(frame)

        session = GeckoSession(
            GeckoSessionSettings.Builder()
                .userAgentMode(GeckoSessionSettings.USER_AGENT_MODE_DESKTOP)
                .viewportMode(GeckoSessionSettings.VIEWPORT_MODE_DESKTOP)
                .build()
        )
        session.permissionDelegate = object : GeckoSession.PermissionDelegate {
            override fun onContentPermissionRequest(
                session: GeckoSession,
                perm: GeckoSession.PermissionDelegate.ContentPermission,
            ): GeckoResult<Int>? = when (perm.permission) {
                GeckoSession.PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS,
                GeckoSession.PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE,
                GeckoSession.PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE ->
                    GeckoResult.fromValue(GeckoSession.PermissionDelegate.ContentPermission.VALUE_ALLOW)
                else -> null
            }
        }
        session.navigationDelegate = object : GeckoSession.NavigationDelegate {
            override fun onCanGoBack(session: GeckoSession, canGoBack: Boolean) {
                this@LennyGeckoActivity.canGoBack = canGoBack
            }

            override fun onLoadRequest(
                session: GeckoSession,
                request: GeckoSession.NavigationDelegate.LoadRequest,
            ): GeckoResult<AllowOrDeny>? {
                val web = webVersionOf(request.uri) ?: return GeckoResult.allow()
                if (web.isNotEmpty()) session.loadUri(web)
                return GeckoResult.deny()
            }
        }
        session.contentDelegate = object : GeckoSession.ContentDelegate {
            override fun onFullScreen(session: GeckoSession, fullScreen: Boolean) {
                this@LennyGeckoActivity.fullScreen = fullScreen
                pointer.visibility = if (fullScreen) View.GONE else View.VISIBLE
            }
        }
        session.open(runtime(this))
        geckoView.setSession(session)
        session.loadUri(url)

        frame.post {
            px = frame.width / 2f
            py = frame.height / 2f
            placePointer()
        }
        Toast.makeText(this, "Arrows move the pointer, OK clicks, Back goes back", Toast.LENGTH_LONG).show()
    }

    private fun placePointer() {
        pointer.translationX = px
        pointer.translationY = py
    }

    private fun move(dx: Int, dy: Int, repeat: Boolean) {
        val now = SystemClock.uptimeMillis()
        speed = if (repeat && now - lastMove < 250) minOf(speed + 0.6f, 6f) else 1f
        lastMove = now
        val step = 22f * speed
        val w = geckoView.width.toFloat()
        val h = geckoView.height.toFloat()
        px += dx * step
        py += dy * step
        // At an edge, scroll the page instead.
        val margin = 30f
        if (py < margin && dy < 0) {
            session.panZoomController.scrollBy(ScreenLength.zero(), ScreenLength.fromPixels(-step * 3.0))
        }
        if (py > h - margin && dy > 0) {
            session.panZoomController.scrollBy(ScreenLength.zero(), ScreenLength.fromPixels(step * 3.0))
        }
        if (px < margin && dx < 0) {
            session.panZoomController.scrollBy(ScreenLength.fromPixels(-step * 3.0), ScreenLength.zero())
        }
        if (px > w - margin && dx > 0) {
            session.panZoomController.scrollBy(ScreenLength.fromPixels(step * 3.0), ScreenLength.zero())
        }
        px = px.coerceIn(0f, maxOf(0f, w - 4f))
        py = py.coerceIn(0f, maxOf(0f, h - 4f))
        placePointer()
    }

    private fun tap() {
        val down = SystemClock.uptimeMillis()
        fun send(action: Int, time: Long) {
            val e = MotionEvent.obtain(down, time, action, px, py, 0)
            e.source = InputDevice.SOURCE_TOUCHSCREEN
            geckoView.dispatchTouchEvent(e)
            e.recycle()
        }
        send(MotionEvent.ACTION_DOWN, down)
        send(MotionEvent.ACTION_UP, down + 60)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        // While a video is full screen, the remote's keys go to the page
        // (space to pause and so on); Back leaves full screen.
        val repeat = event.repeatCount > 0
        if (event.action == KeyEvent.ACTION_DOWN) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_DPAD_UP -> if (!fullScreen) { move(0, -1, repeat); return true }
                KeyEvent.KEYCODE_DPAD_DOWN -> if (!fullScreen) { move(0, 1, repeat); return true }
                KeyEvent.KEYCODE_DPAD_LEFT -> if (!fullScreen) { move(-1, 0, repeat); return true }
                KeyEvent.KEYCODE_DPAD_RIGHT -> if (!fullScreen) { move(1, 0, repeat); return true }
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER,
                KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                    if (!repeat) tap()
                    return true
                }
                KeyEvent.KEYCODE_BACK -> {
                    if (repeat) return true
                    when {
                        fullScreen -> session.exitFullScreen()
                        canGoBack -> session.goBack()
                        else -> finish()
                    }
                    return true
                }
            }
        } else if (event.action == KeyEvent.ACTION_UP) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER,
                KeyEvent.KEYCODE_NUMPAD_ENTER, KeyEvent.KEYCODE_BACK -> return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onDestroy() {
        try {
            session.close()
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    /** The orange arrow the remote moves around. */
    private class PointerView(context: Context) : View(context) {
        private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(244, 162, 89) }
        private val edge = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        private val arrow = Path().apply {
            moveTo(2f, 2f)
            lineTo(2f, 40f)
            lineTo(13f, 30f)
            lineTo(22f, 46f)
            lineTo(29f, 42f)
            lineTo(20f, 27f)
            lineTo(34f, 27f)
            close()
        }

        override fun onDraw(canvas: Canvas) {
            canvas.drawPath(arrow, fill)
            canvas.drawPath(arrow, edge)
        }
    }
}
