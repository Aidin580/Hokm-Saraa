package ir.hokmsara.game

import android.content.Intent
import android.net.Uri
import android.os.Build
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

        // Installed version info is store-neutral and answered here. Everything
        // else is a store update call, implemented per store in StoreUpdate:
        // src/bazaar (BazaarUpdater SDK) or src/myket (no store SDK at all).
        // Every reply is a plain Map so no SDK type crosses the channel boundary.
        MethodChannel(messenger, "hokm_saraa/updater")
            .setMethodCallHandler { call, raw ->
                if (call.method == "packageInfo") {
                    raw.success(packageInfo())
                } else {
                    StoreUpdate.handle(this, call, raw)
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
}
