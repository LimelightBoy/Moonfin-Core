package org.moonfin.androidtv.lenny

import jcifs.CIFSContext
import jcifs.config.PropertyConfiguration
import jcifs.context.BaseContext
import jcifs.smb.NtlmPasswordAuthenticator
import jcifs.smb.SmbFile
import org.json.JSONObject
import java.util.Properties

/** Where Lenny keeps recordings on the NAS, and the login for it. */
data class LennyNas(
    val host: String,
    val share: String,
    val folder: String,
    val user: String,
    val password: String,
) {
    /** smb://host/share/folder/ with a trailing slash. */
    val root: String
        get() {
            val f = folder.trim('/').let { if (it.isEmpty()) "" else "$it/" }
            return "smb://${host.trim()}/${share.trim('/')}/$f"
        }

    fun toJson(): JSONObject = JSONObject()
        .put("host", host).put("share", share).put("folder", folder)
        .put("user", user).put("password", password)

    companion object {
        fun fromMap(map: Map<*, *>?): LennyNas? {
            if (map == null) return null
            val host = map["host"]?.toString().orEmpty()
            val share = map["share"]?.toString().orEmpty()
            if (host.isBlank() || share.isBlank()) return null
            return LennyNas(
                host, share,
                map["folder"]?.toString().orEmpty(),
                map["user"]?.toString().orEmpty(),
                map["password"]?.toString().orEmpty(),
            )
        }

        fun fromJson(json: JSONObject?): LennyNas? {
            if (json == null) return null
            return LennyNas(
                json.optString("host"), json.optString("share"), json.optString("folder"),
                json.optString("user"), json.optString("password"),
            ).takeIf { it.host.isNotBlank() && it.share.isNotBlank() }
        }
    }
}

/** SMB access to the NAS through jcifs-ng. */
object LennySmb {
    private val contexts = HashMap<String, CIFSContext>()

    @Synchronized
    fun context(nas: LennyNas): CIFSContext {
        val key = "${nas.host}|${nas.user}|${nas.password}"
        return contexts.getOrPut(key) {
            val props = Properties().apply {
                setProperty("jcifs.smb.client.minVersion", "SMB202")
                setProperty("jcifs.smb.client.maxVersion", "SMB311")
                setProperty("jcifs.smb.client.responseTimeout", "30000")
                setProperty("jcifs.smb.client.soTimeout", "35000")
            }
            val base = BaseContext(PropertyConfiguration(props))
            if (nas.user.isBlank()) base.withAnonymousCredentials()
            else base.withCredentials(NtlmPasswordAuthenticator(null, nas.user, nas.password))
        }
    }

    fun file(nas: LennyNas, relative: String): SmbFile =
        SmbFile(nas.root + relative.trimStart('/'), context(nas))

    /** Makes sure a folder (relative, ending in /) exists. */
    fun ensureFolder(nas: LennyNas, relative: String) {
        val dir = file(nas, if (relative.endsWith("/")) relative else "$relative/")
        if (!dir.exists()) dir.mkdirs()
    }

    /** The shared folders on the NAS, for picking one. Hidden ($) ones are left out. */
    fun shares(nas: LennyNas): List<String> {
        val root = SmbFile("smb://${nas.host.trim()}/", context(nas))
        return root.listFiles()
            .map { it.name.trimEnd('/') }
            .filter { it.isNotEmpty() && !it.endsWith("$") }
            .sorted()
    }

    /** Writes a small text file (Lenny's settings backup). */
    fun writeText(nas: LennyNas, relative: String, text: String) {
        if (relative.contains("..")) throw IllegalArgumentException("Bad path")
        val f = file(nas, relative)
        f.parent?.let { parent -> SmbFile(parent, context(nas)).let { if (!it.exists()) it.mkdirs() } }
        f.outputStream.use { it.write(text.toByteArray(Charsets.UTF_8)) }
    }

    /** Reads a small text file, or null if it isn't there. */
    fun readText(nas: LennyNas, relative: String): String? {
        if (relative.contains("..")) return null
        val f = file(nas, relative)
        if (!f.exists()) return null
        return f.inputStream.use { String(it.readBytes(), Charsets.UTF_8) }
    }

    /** Checks the login and folder, creating the folder if needed. */
    fun test(nas: LennyNas): String? = try {
        val root = SmbFile(nas.root, context(nas))
        if (!root.exists()) root.mkdirs()
        root.listFiles()
        null
    } catch (e: Throwable) {
        e.message ?: e.javaClass.simpleName
    }

    /** Recordings under [relative] (and one level of folders below it). */
    fun list(nas: LennyNas, relative: String = ""): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        fun walk(dir: SmbFile, depth: Int) {
            for (f in dir.listFiles()) {
                if (f.isDirectory) {
                    if (depth < 2) walk(f, depth + 1)
                } else if (f.name.endsWith(".ts") || f.name.endsWith(".mp4")) {
                    out.add(
                        mapOf(
                            "path" to f.path.removePrefix(nas.root),
                            "name" to f.name,
                            "size" to f.length(),
                            "modified" to f.lastModified(),
                        ),
                    )
                }
            }
        }
        val start = file(nas, if (relative.isEmpty() || relative.endsWith("/")) relative else "$relative/")
        if (start.exists()) walk(start, 0)
        return out.sortedByDescending { it["modified"] as Long }
    }

    /**
     * Deletes one recording. Only files inside Lenny's own recordings folder
     * can go, so nothing else on the NAS can be touched from the app.
     */
    fun delete(nas: LennyNas, relative: String): Boolean {
        val clean = relative.trimStart('/')
        if (clean.contains("..")) return false
        if (!(clean.endsWith(".ts") || clean.endsWith(".mp4"))) return false
        val f = file(nas, clean)
        if (!f.exists()) return true
        f.delete()
        return true
    }
}
