import 'dart:io';

import 'package:myket_iap/myket_iap.dart';
import 'package:myket_iap/util/iab_result.dart';
import 'package:myket_iap/util/purchase.dart';

import 'api_client.dart';

/// Myket In-App Billing (IAP) wrapper with server-side receipt verification.
class MyketBilling {
  static const String rsaPublicKey =
      'MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQClo/LC0wSXG3YMK8xSIn5YwrFXcgi6s0XxRTL91mYC/e/NtVLiR5IRr18y7ZFFjaZ8G73cxBhEUbBy7LH+Jam+rXM07FAz6tyF1n5dV13dPtIu7Q+nisQa5GsDFzQ2vQLNygt8g/LP5WweL+MS2UVhzM6qUpkzbmnlD33XuzCirwIDAQAB';

  static bool _initialized = false;

  static Future<bool> ensureInit() async {
    if (!Platform.isAndroid) return false;
    if (_initialized) return true;
    try {
      final IabResult? res = await MyketIAP.init(
        rsaKey: rsaPublicKey,
        enableDebugLogging: false,
      );
      _initialized = res?.isSuccess() == true;
      return _initialized;
    } catch (_) {
      return false;
    }
  }

  /// Launches Myket purchase flow for [sku], verifies the receipt with our
  /// server (`POST /api/store`), and consumes consumable products (coin packs)
  /// so they can be purchased again.
  ///
  /// Returns `null` on success, or an error code string on failure/cancel.
  static Future<String?> purchaseAndVerify({
    required ApiClient api,
    required String sku,
    required bool consumable,
    required int userId,
  }) async {
    if (!Platform.isAndroid) return 'payments_disabled';
    final ok = await ensureInit();
    if (!ok) return 'myket_not_available';

    try {
      final payload = 'u:$userId:$sku:${DateTime.now().millisecondsSinceEpoch}';
      final Map<dynamic, dynamic> res = await MyketIAP.launchPurchaseFlow(
        sku: sku,
        payload: payload,
      );
      final IabResult? iabRes = res[MyketIAP.RESULT] as IabResult?;
      final Purchase? purchase = res[MyketIAP.PURCHASE] as Purchase?;

      if (iabRes == null || !iabRes.isSuccess() || purchase == null) {
        return 'purchase_cancelled';
      }

      final token = purchase.mToken;
      if (token.isEmpty) return 'invalid_purchase_receipt';

      // Verify receipt on Vercel backend (using MYKET_ACCESS_TOKEN)
      await api.postJson('/api/store', {
        'action': 'purchase',
        'market': 'myket',
        'sku': sku,
        'purchaseToken': token,
      });

      // Consume coin packs after backend confirms so user can buy again
      if (consumable) {
        try {
          await MyketIAP.consume(purchase: purchase);
        } catch (_) {
          // Non-fatal: already credited server-side
        }
      }
      return null;
    } on ApiException catch (e) {
      return e.code;
    } catch (_) {
      return 'network';
    }
  }

  static Future<void> dispose() async {
    if (!_initialized) return;
    try {
      await MyketIAP.dispose();
    } catch (_) {}
    _initialized = false;
  }
}
