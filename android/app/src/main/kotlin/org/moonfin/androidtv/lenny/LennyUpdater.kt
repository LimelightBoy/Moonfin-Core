package org.moonfin.androidtv.lenny

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Lenny: installs a new Lenny that the app downloaded itself, through
 * Android's own installer, so no other app is needed. Android always asks
 * the person to confirm, unless Lenny installed itself last time on Android
 * 12 or newer: then Android lets an app update itself without asking, which
 * is what automatic updates use.
 */
class LennyUpdater(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "lenny/updater"
        private const val ACTION = "org.moonfin.androidtv.LENNY_UPDATE_STATUS"
    }

    private var receiverRegistered = false

    /** An automatic update leaves Android's question unasked: Lenny asks
     *  at its next start instead of popping up over whatever is on. */
    @Volatile private var quiet = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999)
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION && !quiet) {
                @Suppress("DEPRECATION")
                val confirm = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                }
                confirm?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    if (confirm != null) activity.startActivity(confirm)
                } catch (_: Exception) {}
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> result.success(
                Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    activity.packageManager.canRequestPackageInstalls(),
            )
            // Lenny: Android 12+ updates an app without asking when that app
            // installed itself last time.
            "canSilent" -> result.success(
                Build.VERSION.SDK_INT >= 31 && try {
                    activity.packageManager.getInstallSourceInfo(activity.packageName)
                        .installingPackageName == activity.packageName
                } catch (_: Exception) {
                    false
                },
            )
            "inPip" -> result.success(
                Build.VERSION.SDK_INT >= 24 && activity.isInPictureInPictureMode,
            )
            "openInstallSetting" -> {
                try {
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:${activity.packageName}"),
                        )
                    } else {
                        Intent(Settings.ACTION_SECURITY_SETTINGS)
                    }
                    activity.startActivity(intent)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }
            "install" -> {
                val path = call.argument<String>("path")
                quiet = call.argument<Boolean>("quiet") ?: false
                if (path == null || !File(path).exists()) {
                    result.success("missing")
                    return
                }
                thread(name = "lenny-updater") {
                    val answer = try {
                        install(File(path))
                        "started"
                    } catch (e: Exception) {
                        "failed: ${e.message}"
                    }
                    activity.runOnUiThread { result.success(answer) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun install(apk: File) {
        if (!receiverRegistered) {
            val filter = IntentFilter(ACTION)
            if (Build.VERSION.SDK_INT >= 33) {
                activity.applicationContext.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                activity.applicationContext.registerReceiver(receiver, filter)
            }
            receiverRegistered = true
        }
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(apk.length())
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            apk.inputStream().use { input ->
                session.openWrite("lenny.apk", 0, apk.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            val intent = Intent(ACTION).setPackage(activity.packageName)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val pending = PendingIntent.getBroadcast(activity, id, intent, flags)
            session.commit(pending.intentSender)
        }
    }
}
