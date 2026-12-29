package ir.hokmsara.game

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Myket build: no store-update SDK is compiled in. The Dart side does not call
 * these methods on Myket (UpdateService is gated by StoreConfig.isBazaar), and
 * if one arrives it simply reports "not implemented".
 */
internal object StoreUpdate {
    fun handle(activity: MainActivity, call: MethodCall, raw: MethodChannel.Result) {
        raw.notImplemented()
    }
}
