package ir.hokmsara.game

import android.content.Intent
import android.net.Uri
import android.os.Build
import com.farsitel.bazaar.updater.AutoUpdateState
import com.farsitel.bazaar.updater.BazaarAutoUpdater
import com.farsitel.bazaar.updater.BazaarUpdater
import com.farsitel.bazaar.updater.NewVersionState
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Opens external URLs (store pages for forced updates).
        MethodChannel(messenger, "hokm_saraa/url")
            .setMethodCallHandler { call, result ->
                if (call.method == "open") {
                    val url = call.arguments<String>()
                    var opened = false
                    if (!url.isNullOrEmpty()) {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            opened = true
                        } catch (_: Exception) {
                        }
                    }
                    result.success(opened)
                } else {
                    result.notImplemented()
                }
            }

        // Cafe Bazaar in-app update (BazaarUpdater SDK).
        //
        // The SDK only knows about an update when three things line up: the app was
        // installed from Bazaar under this exact package name, it is signed with the
        // published key, and the Bazaar client is on the device. Anything else comes
        // back as "unknown"/"unsupported" and lib/core/update_service.dart falls back
        // to the web store page — so this channel must never be a failure path.
        //
        // Every reply is a plain Map so no SDK type crosses the channel boundary.
        MethodChannel(messenger, "hokm_saraa/updater")
            .setMethodCallHandler { call, raw ->
                val result = Once(raw)
                when (call.method) {
                    "packageInfo" -> result.success(packageInfo())

                    "check" -> checkNewVersion(result)

                    "update" -> {
                        // Opens Bazaar's own update sheet over our screen; when Bazaar
                        // is missing the SDK sends the user to the web page instead.
                        val ok = try {
                            BazaarUpdater.updateApplication(context = this)
                            true
                        } catch (_: Exception) {
                            false
                        }
                        result.success(mapOf("ok" to ok))
                    }

                    // Bazaar already downloaded the update but the device (MIUI in
                    // particular) refused the silent install: re-open its install
                    // dialog. Only meaningful after check reported "downloaded".
                    "installDownloaded" -> installDownloaded(result)

                    "autoState" -> autoState(result)

                    // Opens the Bazaar page where the user turns daily auto-update on.
                    "enableAutoUpdate" -> {
                        val ok = try {
                            BazaarAutoUpdater.enableAutoUpdate(context = this)
                            true
                        } catch (_: Exception) {
                            false
                        }
                        result.success(mapOf("ok" to ok))
                    }

                    else -> raw.notImplemented()
                }
            }
    }

    private fun packageInfo(): Map<String, Any?> = try {
        val info = packageManager.getPackageInfo(packageName, 0)
        @Suppress("DEPRECATION")
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
        mapOf("versionName" to (info.versionName ?: ""), "versionCode" to code)
    } catch (_: Exception) {
        mapOf("versionName" to "", "versionCode" to 0L)
    }

    private fun checkNewVersion(result: Once) {
        try {
            BazaarUpdater.getNewVersionState(context = this) { r ->
                val state = when (r.getState()) {
                    NewVersionState.NEW_VERSION_AVAILABLE -> "available"
                    NewVersionState.NEW_VERSION_DOWNLOADED -> "downloaded"
                    NewVersionState.NO_NEW_VERSION -> "latest"
                    NewVersionState.UNKNOWN -> "unknown"
                    else -> "unknown"
                }
                runOnUiThread {
                    result.success(mapOf("state" to state, "error" to r.getError()?.message))
                }
            }
        } catch (e: Exception) {
            result.success(mapOf("state" to "unknown", "error" to e.message))
        }
    }

    private fun installDownloaded(result: Once) {
        try {
            // The listener form asks Bazaar to confirm it still holds the download
            // before any window opens, so an offline device never shows an install
            // sheet that can do nothing. Must be called from a visible screen.
            BazaarUpdater.installDownloadedUpdate(context = this) { r ->
                runOnUiThread {
                    if (r.isSuccess()) {
                        result.success(mapOf("ok" to true))
                    } else {
                        result.success(
                            mapOf("ok" to false, "error" to r.getError()?.message),
                        )
                    }
                }
            }
        } catch (e: Exception) {
            result.success(mapOf("ok" to false, "error" to e.message))
        }
    }

    private fun autoState(result: Once) {
        try {
            BazaarAutoUpdater.getLastAutoUpdateState(context = this) { r ->
                val state = when (r.getState()) {
                    AutoUpdateState.ENABLED -> "enabled"
                    AutoUpdateState.DISABLED -> "disabled"
                    else -> "unsupported"
                }
                runOnUiThread {
                    result.success(mapOf("state" to state, "error" to r.getError()?.message))
                }
            }
        } catch (e: Exception) {
            result.success(mapOf("state" to "unsupported", "error" to e.message))
        }
    }

    /** Guards a MethodChannel reply: the SDK can answer twice, and Flutter throws. */
    private class Once(private val delegate: MethodChannel.Result) {
        private var done = false

        fun success(value: Any?) {
            if (done) return
            done = true
            delegate.success(value)
        }
    }
}
