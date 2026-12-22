package org.moonfin.androidtv.lenny

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import jcifs.smb.SmbFile
import jcifs.smb.SmbRandomAccessFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/**
 * Lenny's recorder: records channels to the NAS, keeps a pause-and-rewind
 * buffer for the channel being watched, records favourite channels for
 * catch-up, and serves all of it to the player from 127.0.0.1.
 */
object LennyRecorder {
    private const val TAG = "LennyRecorder"
    private const val PREFS = "lenny_recorder"

    lateinit var app: Context
        private set

    private val captures = ConcurrentHashMap<String, LennyCapture>()
    private val active = ConcurrentHashMap<String, Job>()
    @Volatile private var server: ServerSocket? = null
    @Volatile private var schedulerRunning = false

    class Job(
        val id: String,
        val kind: String,
        val title: String,
        val channel: String,
        val url: String,
        val startAt: Long,
        val endAt: Long,
        val nas: LennyNas,
        val folder: String,
    ) {
        @Volatile var bytes = 0L
        @Volatile var error: String? = null
        @Volatile var path: String? = null
        @Volatile var out: OutputStream? = null
        @Volatile var outHour = -1
        @Volatile var wroteInit = false
        @Volatile var startedAt = 0L
        @Volatile var toldError = false
        var listener: LennyCapture.Listener? = null

        fun toJson(): JSONObject = JSONObject()
            .put("id", id).put("kind", kind).put("title", title).put("channel", channel)
            .put("url", url).put("startAt", startAt).put("endAt", endAt)
            .put("nas", nas.toJson()).put("folder", folder)

        fun status(): Map<String, Any?> = mapOf(
            "id" to id, "kind" to kind, "title" to title, "channel" to channel,
            "startAt" to startAt, "endAt" to endAt, "bytes" to bytes,
            "error" to error, "path" to path, "recording" to (startedAt > 0),
        )

        companion object {
            fun fromJson(j: JSONObject): Job? {
                val nas = LennyNas.fromJson(j.optJSONObject("nas")) ?: return null
                return Job(
                    j.optString("id"), j.optString("kind", "record"), j.optString("title"),
                    j.optString("channel"), j.optString("url"), j.optLong("startAt"),
                    j.optLong("endAt"), nas, j.optString("folder", "Recordings"),
                )
            }
        }
    }

    fun init(context: Context) {
        if (::app.isInitialized) return
        app = context.applicationContext
        // Every time Lenny starts, the next recording's alarm is set again.
        Thread({ try { armAlarm() } catch (_: Throwable) {} }, "lenny-record-arm").start()
    }

    private fun prefs() = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---- The schedule ---------------------------------------------------

    private fun saved(): MutableList<Job> {
        val raw = prefs().getString("jobs", "[]") ?: "[]"
        val arr = try { JSONArray(raw) } catch (_: Throwable) { JSONArray() }
        return (0 until arr.length()).mapNotNull { Job.fromJson(arr.getJSONObject(it)) }.toMutableList()
    }

    @Synchronized
    private fun save(jobs: List<Job>) {
        val arr = JSONArray()
        for (j in jobs) arr.put(j.toJson())
        prefs().edit().putString("jobs", arr.toString()).apply()
    }

    /** Adds or replaces a job: a recording (start now or later) or catch-up. */
    @Synchronized
    fun schedule(job: Job) {
        val jobs = saved().filter { it.id != job.id }.toMutableList()
        jobs.add(job)
        save(jobs)
        armAlarm()
        ensureService()
    }

    /** Stops a running job or drops a planned one. */
    @Synchronized
    fun cancel(id: String) {
        save(saved().filter { it.id != id })
        active.remove(id)?.let { finish(it) }
        armAlarm()
    }

    fun planned(): List<Map<String, Any?>> {
        val running = active.keys
        return saved().filter { it.id !in running }.map { it.status() }
    }

    fun running(): List<Map<String, Any?>> = active.values.map { it.status() }

    // ---- Waking up for a recording ---------------------------------------
    //
    // Between recordings nothing needs to run. Android holds an alarm for the
    // next start, so the recorder wakes on time even if Lenny was closed,
    // swiped away or stopped by the TV, and the schedule is armed again when
    // the TV starts up.

    private const val WAKE_EARLY = 2 * 60_000L
    private const val STAY_UP_FOR = 10 * 60_000L

    /** The next planned start that isn't recording yet, or 0. */
    private fun nextStart(): Long = saved()
        .filter { it.kind != "catchup" && it.id !in active.keys && it.endAt > System.currentTimeMillis() }
        .minOfOrNull { it.startAt } ?: 0L

    private fun alarmIntent(): PendingIntent {
        val intent = Intent(app, LennyRecordWake::class.java).setAction(LennyRecordWake.ACTION)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(app, 4712, intent, flags)
    }

    /** Sets Android's alarm for the next recording, or clears it. */
    fun armAlarm() {
        try {
            val am = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val next = nextStart()
            val pi = alarmIntent()
            if (next <= 0L) {
                am.cancel(pi)
                return
            }
            val at = maxOf(System.currentTimeMillis() + 5_000, next - WAKE_EARLY)
            val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            when {
                exact && Build.VERSION.SDK_INT >= 23 -> am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                exact -> am.setExact(AlarmManager.RTC_WAKEUP, at, pi)
                // Without exact alarms Android may run it a few minutes late,
                // so it's asked for earlier.
                Build.VERSION.SDK_INT >= 23 -> am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, maxOf(System.currentTimeMillis() + 5_000, at - 8 * 60_000L), pi)
                else -> am.set(AlarmManager.RTC_WAKEUP, at, pi)
            }
            Log.i(TAG, "next recording wake at $at (exact=$exact)")
        } catch (e: Throwable) {
            Log.w(TAG, "alarm: $e")
        }
    }

    /** From the alarm or the TV starting: run now if something's due soon. */
    fun wake() {
        val next = nextStart()
        val catchup = saved().any { it.kind == "catchup" }
        if (catchup || (next > 0 && next - System.currentTimeMillis() <= STAY_UP_FOR)) {
            ensureService()
        }
        armAlarm()
    }

    fun ensureService() {
        try {
            val intent = Intent(app, LennyRecordService::class.java)
            if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(intent) else app.startService(intent)
        } catch (e: Throwable) {
            Log.w(TAG, "service: $e")
            startScheduler()
        }
    }

    /** Checks the schedule every 15 seconds while there's anything in it. */
    fun startScheduler() {
        if (schedulerRunning) return
        schedulerRunning = true
        Thread({
            try {
                while (true) {
                    val now = System.currentTimeMillis()
                    val jobs = saved()
                    var changed = false
                    for (job in jobs.toList()) {
                        val isCatchup = job.kind == "catchup"
                        if (!isCatchup && job.endAt in 1 until now) {
                            active.remove(job.id)?.let {
                                finish(it)
                                tellFinished(it)
                            }
                            jobs.remove(job)
                            changed = true
                            continue
                        }
                        if (job.startAt <= now + 15_000 && !active.containsKey(job.id)) {
                            begin(job)
                        }
                    }
                    for ((id, job) in active) {
                        if (jobs.none { it.id == id }) {
                            active.remove(id)
                            finish(job)
                        }
                    }
                    if (changed) save(jobs)
                    if (jobs.isEmpty() && active.isEmpty()) break
                    // Nothing recording and the next start is a while off:
                    // the alarm will bring the recorder back in time.
                    if (active.isEmpty() && jobs.none { it.kind == "catchup" }) {
                        val next = nextStart()
                        if (next == 0L || next - System.currentTimeMillis() > STAY_UP_FOR) {
                            armAlarm()
                            break
                        }
                    }
                    Thread.sleep(15_000)
                }
            } catch (_: InterruptedException) {
            } finally {
                schedulerRunning = false
                LennyRecordService.stopIfIdle(force = active.isEmpty())
            }
        }, "lenny-scheduler").apply { isDaemon = true; start() }
    }

    // ---- Recording ------------------------------------------------------

    private fun stamp(t: Long, pattern: String) = SimpleDateFormat(pattern, Locale.UK).format(Date(t))

    private fun safe(name: String) = name.replace(Regex("[\\\\/:*?\"<>|]"), " ").trim().take(80).ifEmpty { "Recording" }

    /** Lenny: a phone notification when a recording ends. */
    private fun tellFinished(job: Job) {
        if (job.kind != "record" || !LennyNotify.recordingsOn(app)) return
        if (job.bytes <= 0L) {
            LennyNotify.send(
                app, "Recording failed",
                "${job.title} on ${job.channel} didn't record." +
                    (job.error?.let { " $it" } ?: ""),
                "warning",
            )
        } else {
            val mb = job.bytes / (1024 * 1024)
            LennyNotify.send(app, "Recording finished", "${job.title} on ${job.channel} · $mb MB", "white_check_mark")
        }
    }

    private fun begin(job: Job) {
        active[job.id] = job
        job.startedAt = System.currentTimeMillis()
        if (job.kind == "record" && LennyNotify.recordingsOn(app)) {
            LennyNotify.send(app, "Recording started", "${job.title} on ${job.channel}", "red_circle")
        }
        val capture = captureFor(job.url, keepSegments = 30)
        val listener = object : LennyCapture.Listener {
            override fun onSegment(bytes: ByteArray, init: ByteArray?) {
                if (active[job.id] !== job) return
                try {
                    write(job, bytes, init)
                } catch (e: Throwable) {
                    job.error = e.message ?: e.javaClass.simpleName
                    Log.w(TAG, "write ${job.title}: ${job.error}")
                    if (job.kind == "record" && !job.toldError && LennyNotify.recordingsOn(app)) {
                        job.toldError = true
                        LennyNotify.send(
                            app, "Recording problem",
                            "Lenny couldn't save ${job.title} to the NAS: ${job.error}",
                            "warning",
                        )
                    }
                    try { job.out?.close() } catch (_: Throwable) {}
                    job.out = null
                }
            }
        }
        job.listener = listener
        capture.listeners.add(listener)
        capture.start()
    }

    private fun write(job: Job, bytes: ByteArray, init: ByteArray?) {
        val ext = if (init != null) "mp4" else "ts"
        if (job.kind == "catchup") {
            val hour = (System.currentTimeMillis() / 3_600_000L).toInt()
            if (hour != job.outHour) {
                try { job.out?.close() } catch (_: Throwable) {}
                job.out = null
                job.outHour = hour
                job.wroteInit = false
                prune(job)
            }
        }
        if (job.out == null) {
            val folder = "${job.folder.trim('/')}/"
            LennySmb.ensureFolder(job.nas, folder)
            val name = if (job.kind == "catchup") {
                "${stamp(System.currentTimeMillis(), "yyyy-MM-dd HH")}00.$ext"
            } else {
                "${safe(job.title)} - ${stamp(job.startedAt, "yyyy-MM-dd HHmm")}.$ext"
            }
            val rel = folder + name
            val file = LennySmb.file(job.nas, rel)
            job.out = file.openOutputStream(true)
            job.path = rel
        }
        val out = job.out ?: return
        if (init != null && !job.wroteInit) {
            out.write(init)
            job.wroteInit = true
        }
        out.write(bytes)
        out.flush()
        job.bytes += bytes.size
        job.error = null
    }

    /** Catch-up keeps a day: older hours are deleted. */
    private fun prune(job: Job) {
        try {
            val dir = LennySmb.file(job.nas, "${job.folder.trim('/')}/")
            if (!dir.exists()) return
            val cutoff = System.currentTimeMillis() - 24 * 3_600_000L
            for (f in dir.listFiles()) {
                if (!f.isDirectory && f.lastModified() < cutoff &&
                    (f.name.endsWith(".ts") || f.name.endsWith(".mp4"))
                ) {
                    f.delete()
                }
            }
        } catch (e: Throwable) {
            Log.w(TAG, "prune: $e")
        }
    }

    private fun finish(job: Job) {
        job.listener?.let { l -> captures[job.url]?.listeners?.remove(l) }
        try { job.out?.close() } catch (_: Throwable) {}
        job.out = null
        releaseIfUnused(job.url)
    }

    // ---- Captures and the pause buffer ------------------------------------

    private val watching = ConcurrentHashMap<String, Long>()

    private fun dirFor(url: String) = File(app.cacheDir, "lenny_ts/${Integer.toHexString(url.hashCode())}")

    @Synchronized
    private fun captureFor(url: String, keepSegments: Int): LennyCapture {
        captures[url]?.let { if (it.running) return it }
        val dir = dirFor(url)
        dir.deleteRecursively()
        val capture = LennyCapture(url, dir, maxSegments = keepSegments)
        captures[url] = capture
        return capture
    }

    @Synchronized
    private fun releaseIfUnused(url: String) {
        if (watching.containsKey(url)) return
        if (active.values.any { it.url == url }) return
        captures.remove(url)?.let {
            it.stop()
            it.dir.deleteRecursively()
        }
    }

    /**
     * Starts (or joins) the pause buffer for a channel and gives the address
     * the player should play instead: an EVENT playlist that can be paused
     * and rewound, up to about [minutes] back.
     */
    fun watch(url: String, minutes: Int): String {
        val port = ensureServer()
        // Segments are 2 to 10 seconds; keep roughly [minutes] of them.
        val capture = captures[url]?.takeIf { it.running } ?: captureFor(url, keepSegments = minutes * 20)
        watching[url] = System.currentTimeMillis()
        capture.start()
        // Wait for the first two segments so the player has something to play.
        val deadline = System.currentTimeMillis() + 12_000
        while (System.currentTimeMillis() < deadline && capture.running &&
            capture.bufferedSeconds < 4.0
        ) {
            Thread.sleep(150)
        }
        if (!capture.running && capture.bufferedSeconds <= 0.0) {
            throw IllegalStateException(capture.lastError ?: "The channel didn't start")
        }
        return "http://127.0.0.1:$port/t/${capture.dir.name}/index.m3u8"
    }

    fun unwatch(url: String) {
        watching.remove(url)
        releaseIfUnused(url)
    }

    /** How far back the buffer for [url] reaches, in seconds. */
    fun buffered(url: String): Double = captures[url]?.bufferedSeconds ?: 0.0

    // ---- The local server -------------------------------------------------

    @Synchronized
    fun ensureServer(): Int {
        server?.let { if (!it.isClosed) return it.localPort }
        val s = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"))
        server = s
        Thread({
            while (!s.isClosed) {
                val socket = try { s.accept() } catch (_: Throwable) { break }
                Thread({ serve(socket) }, "lenny-http").apply { isDaemon = true; start() }
            }
        }, "lenny-server").apply { isDaemon = true; start() }
        return s.localPort
    }

    /** The address a NAS recording plays from, for the player. */
    fun nasUrl(nas: LennyNas, relative: String): String {
        val port = ensureServer()
        prefs().edit().putString("nas", nas.toJson().toString()).apply()
        return "http://127.0.0.1:$port/nas?path=${java.net.URLEncoder.encode(relative, "UTF-8")}"
    }

    /**
     * Lenny: the address that plays a channel "from the start": the catch-up
     * hours in [folder] from [fromMs] onwards, or one recording at [path]
     * that may still be growing. Played as one long stream that follows the
     * live end, so a programme that's still on carries on to now.
     */
    fun fromUrl(nas: LennyNas, folder: String?, path: String?, fromMs: Long): String {
        val port = ensureServer()
        prefs().edit().putString("nas", nas.toJson().toString()).apply()
        val enc = { v: String -> java.net.URLEncoder.encode(v, "UTF-8") }
        return if (path != null) {
            "http://127.0.0.1:$port/from?path=${enc(path)}"
        } else {
            "http://127.0.0.1:$port/from?folder=${enc(folder ?: "")}&t=$fromMs"
        }
    }

    private fun serveFrom(out: OutputStream, target: String) {
        val params = target.substringAfter('?', "").split('&').associate {
            it.substringBefore('=') to URLDecoder.decode(it.substringAfter('=', ""), "UTF-8")
        }
        val nas = LennyNas.fromJson(try { JSONObject(prefs().getString("nas", "{}") ?: "{}") } catch (_: Throwable) { null })
        val single = params["path"]
        val folder = params["folder"]?.trim('/')
        if (nas == null || (single == null && folder.isNullOrEmpty()) ||
            (single ?: "").contains("..") || (folder ?: "").contains("..")
        ) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray()); return
        }
        val hourMs = 3_600_000L
        val names = SimpleDateFormat("yyyy-MM-dd HH", Locale.UK)
        fun hourFile(h: Long) = LennySmb.file(nas, "$folder/${names.format(Date(h * hourMs))}00.ts")
        var file: SmbFile
        var hour = 0L
        var pos = 0L
        if (single != null) {
            file = LennySmb.file(nas, single)
            if (!file.exists()) {
                out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray()); return
            }
        } else {
            // A minute early, so the start isn't missed.
            val from = (params["t"]?.toLongOrNull() ?: 0L) - 60_000L
            hour = from / hourMs
            val nowHour = System.currentTimeMillis() / hourMs
            file = hourFile(hour)
            while (!file.exists() && hour < nowHour) {
                hour++
                file = hourFile(hour)
            }
            if (!file.exists()) {
                out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray()); return
            }
            val into = from - hour * hourMs
            if (into > 0) {
                val size = file.length()
                val span = if (hour < nowHour) hourMs else maxOf(1L, System.currentTimeMillis() - hour * hourMs)
                pos = (size.toDouble() * minOf(1.0, into.toDouble() / span)).toLong()
                pos -= pos % 188
            }
        }
        out.write(
            "HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
                .toByteArray(),
        )
        val buf = ByteArray(256 * 1024)
        var idle = 0
        while (true) {
            var got = 0
            val raf = SmbRandomAccessFile(file, "r")
            try {
                raf.seek(pos)
                while (true) {
                    val n = raf.read(buf, 0, buf.size)
                    if (n <= 0) break
                    out.write(buf, 0, n) // Throws once the player has gone.
                    pos += n
                    got += n
                }
            } finally {
                try { raf.close() } catch (_: Throwable) {}
            }
            out.flush()
            if (got > 0) idle = 0
            // The next hour's file, once this one is finished.
            if (single == null && hour < System.currentTimeMillis() / hourMs) {
                val next = hourFile(hour + 1)
                if (next.exists()) {
                    hour++
                    file = next
                    pos = 0
                    continue
                }
            }
            idle++
            // Nothing new for a minute: the recording has stopped.
            if (idle > 60) return
            Thread.sleep(1000)
        }
    }

    private fun serve(socket: Socket) {
        socket.use { sock ->
            try {
                val input = sock.getInputStream().bufferedReader()
                val requestLine = input.readLine() ?: return
                var range: String? = null
                while (true) {
                    val h = input.readLine() ?: break
                    if (h.isEmpty()) break
                    if (h.lowercase(Locale.US).startsWith("range:")) range = h.substringAfter(':').trim()
                }
                val target = requestLine.split(" ").getOrNull(1) ?: "/"
                val out = sock.getOutputStream()
                when {
                    target.startsWith("/t/") -> serveLocal(out, target.removePrefix("/t/"), range)
                    target.startsWith("/nas") -> serveNas(out, target, range)
                    target.startsWith("/from") -> serveFrom(out, target)
                    else -> out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray())
                }
                out.flush()
            } catch (_: Throwable) {
            }
        }
    }

    private fun contentType(name: String) = when {
        name.endsWith(".m3u8") -> "application/vnd.apple.mpegurl"
        name.endsWith(".mp4") || name.endsWith(".m4s") -> "video/mp4"
        else -> "video/mp2t"
    }

    private fun serveLocal(out: OutputStream, path: String, range: String?) {
        val clean = path.substringBefore('?')
        if (clean.contains("..")) {
            out.write("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n".toByteArray()); return
        }
        val file = File(File(app.cacheDir, "lenny_ts"), clean)
        if (!file.exists()) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray()); return
        }
        val bytes = file.readBytes()
        sendRange(out, bytes.size.toLong(), range, contentType(file.name), file.name.endsWith(".m3u8")) { start, len ->
            out.write(bytes, start.toInt(), len.toInt())
        }
    }

    private fun serveNas(out: OutputStream, target: String, range: String?) {
        val query = target.substringAfter('?', "")
        val rel = query.split('&').firstOrNull { it.startsWith("path=") }
            ?.removePrefix("path=")?.let { URLDecoder.decode(it, "UTF-8") }
        val nas = LennyNas.fromJson(try { JSONObject(prefs().getString("nas", "{}") ?: "{}") } catch (_: Throwable) { null })
        if (rel == null || nas == null || rel.contains("..")) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray()); return
        }
        val file: SmbFile = LennySmb.file(nas, rel)
        val size = file.length()
        sendRange(out, size, range, contentType(rel), false) { start, len ->
            val raf = SmbRandomAccessFile(file, "r")
            try {
                raf.seek(start)
                val buf = ByteArray(256 * 1024)
                var left = len
                while (left > 0) {
                    val n = raf.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
                    if (n <= 0) break
                    out.write(buf, 0, n)
                    left -= n
                }
            } finally {
                try { raf.close() } catch (_: Throwable) {}
            }
        }
    }

    private fun sendRange(
        out: OutputStream,
        size: Long,
        range: String?,
        type: String,
        noCache: Boolean,
        body: (Long, Long) -> Unit,
    ) {
        var start = 0L
        var end = size - 1
        val partial = range != null && range.startsWith("bytes=")
        if (partial) {
            val spec = range!!.removePrefix("bytes=").split(',').first()
            val a = spec.substringBefore('-')
            val b = spec.substringAfter('-')
            if (a.isNotEmpty()) start = a.toLong()
            if (b.isNotEmpty()) end = minOf(b.toLong(), size - 1)
            if (a.isEmpty() && b.isNotEmpty()) { start = maxOf(0, size - b.toLong()); end = size - 1 }
        }
        val len = maxOf(0L, end - start + 1)
        val head = StringBuilder()
        head.append(if (partial) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n")
        head.append("Content-Type: $type\r\nContent-Length: $len\r\nAccept-Ranges: bytes\r\n")
        if (partial) head.append("Content-Range: bytes $start-$end/$size\r\n")
        if (noCache) head.append("Cache-Control: no-cache\r\n")
        head.append("Connection: close\r\n\r\n")
        out.write(head.toString().toByteArray())
        if (len > 0) body(start, len)
    }
}

/** Keeps recordings going while the TV shows something else. */
class LennyRecordService : Service() {
    companion object {
        @Volatile private var instance: LennyRecordService? = null

        fun stopIfIdle(force: Boolean = false) {
            val s = instance ?: return
            if (LennyRecorder.running().isEmpty() && (force || LennyRecorder.planned().isEmpty())) {
                s.stopForeground(true)
                s.stopSelf()
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        instance = this
        LennyRecorder.init(this)
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel("lenny_recorder", "Lenny recordings", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "lenny_recorder") else @Suppress("DEPRECATION") Notification.Builder(this)
        val notification = builder
            .setContentTitle("Lenny")
            .setContentText("Recording or waiting to record")
            .setSmallIcon(android.R.drawable.presence_video_online)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(4711, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(4711, notification)
        }
        LennyRecorder.startScheduler()
        return START_STICKY
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }
}


/**
 * Lenny: wakes the recorder for the next recording (Android's alarm), and
 * sets the schedule up again after the TV starts or Lenny is updated.
 */
class LennyRecordWake : android.content.BroadcastReceiver() {
    companion object {
        const val ACTION = "org.moonfin.androidtv.LENNY_RECORD_WAKE"
    }

    override fun onReceive(context: Context, intent: Intent) {
        LennyRecorder.init(context)
        val pending = goAsync()
        Thread({
            try {
                LennyRecorder.wake()
            } catch (e: Throwable) {
                Log.w("LennyRecorder", "wake: $e")
            } finally {
                pending.finish()
            }
        }, "lenny-record-wake").start()
    }
}
