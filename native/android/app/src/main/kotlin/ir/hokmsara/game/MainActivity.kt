package ir.hokmsara.game

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Opens external URLs (store pages for forced updates).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hokm_saraa/url")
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
    }
}
