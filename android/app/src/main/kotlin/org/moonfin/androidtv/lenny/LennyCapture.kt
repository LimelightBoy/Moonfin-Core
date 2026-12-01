package org.moonfin.androidtv.lenny

import android.util.Log
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Pulls a live stream into numbered segment files in [dir], with an EVENT
 * playlist beside them that the player can pause and rewind through.
 * HLS streams are copied a segment at a time (decrypting AES-128 ones);
 * anything else is cut into 6-second-ish pieces as it arrives. Each new
 * segment is also handed to every listener, for recordings to the NAS.
 */
class LennyCapture(
    val url: String,
    val dir: File,
    private val maxSegments: Int = 900,
) {
    interface Listener {
        fun onSegment(bytes: ByteArray, init: ByteArray?)
    }

    @Volatile var running = false
        private set
    @Volatile var lastError: String? = null
    val listeners = java.util.concurrent.CopyOnWriteArrayList<Listener>()
    private var thread: Thread? = null

    private data class Seg(val index: Long, val name: String, val duration: Double)

    private val segments = ArrayDeque<Seg>()
    private var nextIndex = 0L
    private var firstSequence = 0L
    private var initBytes: ByteArray? = null
    private var targetDuration = 6
    @Volatile var startedAt = System.currentTimeMillis()
        private set

    /** Seconds held, from the oldest kept segment to the live edge. */
    val bufferedSeconds: Double
        @Synchronized get() = segments.sumOf { it.duration }

    val playlistFile: File get() = File(dir, "index.m3u8")

    fun start() {
        if (running) return
        running = true
        dir.mkdirs()
        startedAt = System.currentTimeMillis()
        thread = Thread({ loop() }, "lenny-capture").apply { isDaemon = true; start() }
    }

    fun stop() {
        running = false
        thread?.interrupt()
    }

    private fun open(u: String): HttpURLConnection {
        var current = URL(u)
        repeat(5) {
            val c = current.openConnection() as HttpURLConnection
            c.connectTimeout = 15000
            c.readTimeout = 30000
            c.instanceFollowRedirects = true
            c.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 12; Lenny) AppleWebKit/537.36")
            val code = c.responseCode
            if (code in 300..399) {
                val loc = c.getHeaderField("Location") ?: return c
                current = URL(current, loc)
                c.disconnect()
            } else {
                return c
            }
        }
        return current.openConnection() as HttpURLConnection
    }

    private fun text(u: String): Pair<String, String> {
        val c = open(u)
        try {
            return c.inputStream.bufferedReader().readText() to c.url.toString()
        } finally {
            c.disconnect()
        }
    }

    private fun bytes(u: String): ByteArray {
        val c = open(u)
        try {
            return c.inputStream.use(InputStream::readBytes)
        } finally {
            c.disconnect()
        }
    }

    private fun loop() {
        try {
            val (first, base) = text(url)
            if (first.trimStart().startsWith("#EXTM3U")) hls(first, base) else raw()
        } catch (e: InterruptedException) {
            // Stopped.
        } catch (e: Throwable) {
            lastError = e.message ?: e.javaClass.simpleName
            Log.w("LennyCapture", "capture ended: $lastError")
        } finally {
            running = false
            writePlaylist(ended = true)
        }
    }

    /** Picks the best variant of a master playlist. */
    private fun mediaPlaylist(text: String, base: String): String {
        if (!text.contains("#EXT-X-STREAM-INF")) return base
        var best = -1L
        var bestUri: String? = null
        val lines = text.lines()
        for (i in lines.indices) {
            val line = lines[i].trim()
            if (line.startsWith("#EXT-X-STREAM-INF")) {
                val bw = Regex("BANDWIDTH=(\\d+)").find(line)?.groupValues?.get(1)?.toLongOrNull() ?: 0L
                val uri = lines.drop(i + 1).firstOrNull { it.isNotBlank() && !it.startsWith("#") }?.trim()
                // Up to about 8 Mbps: enough for HD without filling the NAS.
                if (uri != null && bw > best && (bw <= 8_000_000 || bestUri == null)) {
                    best = bw
                    bestUri = uri
                }
            }
        }
        return URL(URL(base), bestUri ?: return base).toString()
    }

    private fun hls(firstText: String, firstBase: String) {
        val mediaUrl = mediaPlaylist(firstText, firstBase)
        val seen = HashSet<String>()
        var key: ByteArray? = null
        var keyUri: String? = null
        while (running) {
            val (text, base) = text(mediaUrl)
            var seq = Regex("#EXT-X-MEDIA-SEQUENCE:(\\d+)").find(text)?.groupValues?.get(1)?.toLongOrNull() ?: 0L
            targetDuration = Regex("#EXT-X-TARGETDURATION:(\\d+)").find(text)?.groupValues?.get(1)?.toIntOrNull() ?: 6
            var duration = targetDuration.toDouble()
            var iv: ByteArray? = null
            var method = "NONE"
            for (raw in text.lines()) {
                val line = raw.trim()
                when {
                    line.startsWith("#EXT-X-MAP") -> {
                        val uri = Regex("URI=\"([^\"]+)\"").find(line)?.groupValues?.get(1)
                        if (uri != null && initBytes == null) {
                            initBytes = bytes(URL(URL(base), uri).toString())
                            File(dir, "init.mp4").writeBytes(initBytes!!)
                        }
                    }
                    line.startsWith("#EXT-X-KEY") -> {
                        method = Regex("METHOD=([A-Z0-9-]+)").find(line)?.groupValues?.get(1) ?: "NONE"
                        val uri = Regex("URI=\"([^\"]+)\"").find(line)?.groupValues?.get(1)
                        iv = Regex("IV=0[xX]([0-9a-fA-F]+)").find(line)?.groupValues?.get(1)?.let { hex ->
                            hex.padStart(32, '0').chunked(2).map { it.toInt(16).toByte() }.toByteArray()
                        }
                        if (method == "AES-128" && uri != null && uri != keyUri) {
                            keyUri = uri
                            key = bytes(URL(URL(base), uri).toString())
                        }
                    }
                    line.startsWith("#EXTINF:") -> {
                        duration = line.removePrefix("#EXTINF:").substringBefore(',').toDoubleOrNull() ?: duration
                    }
                    line.isNotEmpty() && !line.startsWith("#") -> {
                        val segUrl = URL(URL(base), line).toString()
                        val id = "$seq|${line.substringBefore('?')}"
                        if (seen.add(id)) {
                            var data = bytes(segUrl)
                            if (method == "AES-128" && key != null) {
                                val ivBytes = iv ?: ByteArray(16).also { b ->
                                    var s = seq
                                    for (i in 15 downTo 8) { b[i] = (s and 0xff).toByte(); s = s shr 8 }
                                }
                                val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
                                cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(ivBytes))
                                data = cipher.doFinal(data)
                            }
                            add(data, duration)
                        }
                        seq++
                    }
                }
                if (!running) return
            }
            if (text.contains("#EXT-X-ENDLIST")) return
            if (seen.size > 5000) seen.clear()
            Thread.sleep((targetDuration * 500L).coerceIn(1000L, 6000L))
        }
    }

    /** A plain stream: cut into pieces of about 2 MB as it arrives. */
    private fun raw() {
        val c = open(url)
        try {
            c.inputStream.use { input ->
                val buffer = ByteArray(188 * 1024)
                val piece = java.io.ByteArrayOutputStream()
                var pieceStart = System.currentTimeMillis()
                while (running) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    piece.write(buffer, 0, n)
                    if (piece.size() >= 2 * 1024 * 1024) {
                        val secs = (System.currentTimeMillis() - pieceStart) / 1000.0
                        add(piece.toByteArray(), secs.coerceAtLeast(1.0))
                        piece.reset()
                        pieceStart = System.currentTimeMillis()
                    }
                }
            }
        } finally {
            c.disconnect()
        }
    }

    private fun add(data: ByteArray, duration: Double) {
        val ext = if (initBytes != null) "m4s" else "ts"
        val index = nextIndex++
        val name = "seg_$index.$ext"
        File(dir, name).writeBytes(data)
        synchronized(this) {
            segments.addLast(Seg(index, name, duration))
            while (segments.size > maxSegments) {
                val old = segments.removeFirst()
                File(dir, old.name).delete()
                firstSequence = segments.firstOrNull()?.index ?: nextIndex
            }
        }
        writePlaylist(ended = false)
        for (l in listeners) {
            try { l.onSegment(data, initBytes) } catch (e: Throwable) { Log.w("LennyCapture", "listener: $e") }
        }
    }

    @Synchronized
    private fun writePlaylist(ended: Boolean) {
        val sb = StringBuilder("#EXTM3U\n#EXT-X-VERSION:7\n")
        val trimmed = firstSequence > 0
        if (!trimmed) sb.append("#EXT-X-PLAYLIST-TYPE:EVENT\n")
        val target = maxOf(targetDuration, segments.maxOfOrNull { kotlin.math.ceil(it.duration).toInt() } ?: targetDuration)
        sb.append("#EXT-X-TARGETDURATION:$target\n")
        sb.append("#EXT-X-MEDIA-SEQUENCE:${segments.firstOrNull()?.index ?: 0}\n")
        if (initBytes != null) sb.append("#EXT-X-MAP:URI=\"init.mp4\"\n")
        for (s in segments) sb.append("#EXTINF:${"%.3f".format(java.util.Locale.US, s.duration)},\n${s.name}\n")
        if (ended) sb.append("#EXT-X-ENDLIST\n")
        val tmp = File(dir, "index.m3u8.tmp")
        tmp.writeText(sb.toString())
        tmp.renameTo(playlistFile)
    }
}
