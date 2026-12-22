package org.moonfin.androidtv.lenny

import android.content.Context
import android.util.Log
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Lenny: recording alerts on the phone through ntfy (ntfy.sh), to the same
 * topic as Lenny's other phone alerts. The topic and switches are set in
 * Lenny's settings on the Flutter side and read here from its preferences.
 */
object LennyNotify {
    private const val TAG = "LennyNotify"

    private fun prefs(context: Context) =
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    private fun topic(context: Context): String? {
        // The topic set in Settings > Lenny > Phone alerts; empty means none.
        return prefs(context).getString("flutter.plus_ntfy_topic", null)?.trim()?.takeIf { it.isNotEmpty() }
    }

    fun recordingsOn(context: Context): Boolean =
        prefs(context).getBoolean("flutter.lenny_ntfy_recordings", true)

    /** Sends in the background; failures are only logged. */
    fun send(context: Context, title: String, message: String, tags: String = "tv") {
        val t = topic(context) ?: return
        Thread({
            try {
                val c = URL("https://ntfy.sh/" + URLEncoder.encode(t, "UTF-8"))
                    .openConnection() as HttpURLConnection
                c.requestMethod = "POST"
                c.connectTimeout = 10_000
                c.readTimeout = 10_000
                c.doOutput = true
                // Headers must be plain ASCII; ntfy reads RFC 2047 for the rest.
                c.setRequestProperty("Title", "=?UTF-8?B?" +
                    android.util.Base64.encodeToString(title.toByteArray(), android.util.Base64.NO_WRAP) + "?=")
                c.setRequestProperty("Tags", tags)
                c.outputStream.use { it.write(message.toByteArray()) }
                c.responseCode
                c.disconnect()
            } catch (e: Throwable) {
                Log.w(TAG, "send: $e")
            }
        }, "lenny-notify").apply { isDaemon = true; start() }
    }
}
