package ir.hokmsara.game

import com.farsitel.bazaar.updater.AutoUpdateState
import com.farsitel.bazaar.updater.BazaarAutoUpdater
import com.farsitel.bazaar.updater.BazaarUpdater
import com.farsitel.bazaar.updater.NewVersionState
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Cafe Bazaar build: in-app update through the BazaarUpdater SDK.
 *
 * The SDK only knows about an update when three things line up: the app was
 * installed from Bazaar under this exact package name, it is signed with the
 * published key, and the Bazaar client is on the device. Anything else comes
 * back as "unknown"/"unsupported" and lib/core/update_service.dart falls back
 * to the web store page, so this channel must never be a failure path.
 */
internal object StoreUpdate {
    fun handle(activity: MainActivity, call: MethodCall, raw: MethodChannel.Result) {
        val result = Once(raw)
        when (call.method) {
            "check" -> checkNewVersion(activity, result)

            "update" -> {
                // Opens Bazaar's own update sheet over our screen; when Bazaar
                // is missing the SDK sends the user to the web page instead.
                val ok = try {
                    BazaarUpdater.updateApplication(context = activity)
                    true
                } catch (_: Exception) {
                    false
                }
                result.success(mapOf("ok" to ok))
            }

            // Bazaar already downloaded the update but the device (MIUI in
            // particular) refused the silent install: re-open its install
            // dialog. Only meaningful after check reported "downloaded".
            "installDownloaded" -> installDownloaded(activity, result)

            "autoState" -> autoState(activity, result)

            // Opens the Bazaar page where the user turns daily auto-update on.
            "enableAutoUpdate" -> {
                val ok = try {
                    BazaarAutoUpdater.enableAutoUpdate(context = activity)
                    true
                } catch (_: Exception) {
                    false
                }
                result.success(mapOf("ok" to ok))
            }

            else -> raw.notImplemented()
        }
    }

    private fun checkNewVersion(activity: MainActivity, result: Once) {
        try {
            BazaarUpdater.getNewVersionState(context = activity) { r ->
                val state = when (r.getState()) {
                    NewVersionState.NEW_VERSION_AVAILABLE -> "available"
                    NewVersionState.NEW_VERSION_DOWNLOADED -> "downloaded"
                    NewVersionState.NO_NEW_VERSION -> "latest"
                    NewVersionState.UNKNOWN -> "unknown"
                    else -> "unknown"
                }
                activity.runOnUiThread {
                    result.success(mapOf("state" to state, "error" to r.getError()?.message))
                }
            }
        } catch (e: Exception) {
            result.success(mapOf("state" to "unknown", "error" to e.message))
        }
    }

    private fun installDownloaded(activity: MainActivity, result: Once) {
        try {
            // The listener form asks Bazaar to confirm it still holds the download
            // before any window opens, so an offline device never shows an install
            // sheet that can do nothing. Must be called from a visible screen.
            BazaarUpdater.installDownloadedUpdate(context = activity) { r ->
                activity.runOnUiThread {
                    if (r.isSuccess()) {
                        result.success(mapOf("ok" to true))
                    } else {
                        result.success(mapOf("ok" to false, "error" to r.getError()?.message))
                    }
                }
            }
        } catch (e: Exception) {
            result.success(mapOf("ok" to false, "error" to e.message))
        }
    }

    private fun autoState(activity: MainActivity, result: Once) {
        try {
            BazaarAutoUpdater.getLastAutoUpdateState(context = activity) { r ->
                val state = when (r.getState()) {
                    AutoUpdateState.ENABLED -> "enabled"
                    AutoUpdateState.DISABLED -> "disabled"
                    else -> "unsupported"
                }
                activity.runOnUiThread {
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
