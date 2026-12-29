import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:myket_iap/myket_iap.dart';
import 'package:myket_iap/util/iab_result.dart';
import 'package:myket_iap/util/inventory.dart';
import 'package:myket_iap/util/purchase.dart';

import 'api_client.dart';
import 'bazaar_pay.dart' show BazaarOutcome;
import 'store_config.dart';

/// Myket in-app billing (myket_iap plugin + POST /api/store/myket).
///
/// Same contract as [BazaarPay]: the Myket sheet takes the money, the server
/// asks Myket about the purchase token itself and credits coins once, and only
/// then does the app consume the purchase so the same pack can be bought again.
///
/// Wired only in the `STORE=myket` build that also has `MYKET_BILLING_KEY` (the
/// panel's RSA public key). Myket rule 13 requires its own billing for virtual
/// goods, so this never runs in the Bazaar build, and Bazaar's gateway never
/// runs here.
class MyketPay {
  static const String billingKey = String.fromEnvironment('MYKET_BILLING_KEY');

  static bool get wired =>
      !kIsWeb &&
      Platform.isAndroid &&
      StoreConfig.isMyket &&
      billingKey.isNotEmpty;

  static bool _ready = false;

  static Future<bool> _init() async {
    if (!wired) return false;
    if (_ready) return true;
    try {
      final IabResult? r = await MyketIAP.init(rsaKey: billingKey)
          .timeout(const Duration(seconds: 8));
      _ready = r != null && r.isSuccess();
    } catch (_) {
      _ready = false;
    }
    return _ready;
  }

  /// Full flow for one coin pack: Myket sheet → server verification → consume.
  ///
  /// [payload] is the buyer's public id. It goes out as the developer payload
  /// and the server refuses a purchase whose payload is not that id.
  static Future<BazaarOutcome> buyPack(
    ApiClient api, {
    required String productId,
    required int payload,
  }) async {
    if (!wired) return BazaarOutcome.fail('unsupported');
    if (!await _init()) return BazaarOutcome.fail('error');

    Map<dynamic, dynamic> response = {};
    try {
      response = await MyketIAP.launchPurchaseFlow(
        sku: productId,
        payload: '$payload',
      );
    } catch (_) {
      return BazaarOutcome.fail('error');
    }

    final IabResult? result = response[MyketIAP.RESULT] as IabResult?;
    final Purchase? purchase = response[MyketIAP.PURCHASE] as Purchase?;
    if (result == null || !result.isSuccess() || purchase == null) {
      final code = result?.mResponse ?? 0;
      // 1 / -1005: the user closed the sheet.
      if (code == 1 || code == -1005) return BazaarOutcome.fail('canceled');
      // 7: already owned, an earlier purchase that was never consumed. Settle
      // it now; the next store visit shows the new balance.
      if (code == 7) await sync(api, {productId});
      return BazaarOutcome.fail('error');
    }

    final int? balance = await _credit(api, purchase.mSku, purchase.mToken);
    if (balance == null) {
      // Not credited (yet): the purchase stays unconsumed on Myket, and the
      // next sync sends the same token again.
      return BazaarOutcome.fail('unverified', token: purchase.mToken);
    }
    await _consume(purchase);
    return BazaarOutcome.ok(balance);
  }

  /// Settles every unconsumed pack Myket still holds for this user: a purchase
  /// whose app was killed before it reached the server is credited now, and a
  /// credited one is only consumed. Safe to call often (the server is
  /// idempotent). [packIds] limits it to our consumables, never anything else.
  static Future<void> sync(ApiClient api, Set<String> packIds) async {
    if (!await _init()) return;
    try {
      final Map<dynamic, dynamic> response = await MyketIAP.queryInventory(
        querySkuDetails: false,
      ).timeout(const Duration(seconds: 12));
      final Inventory? inv = response[MyketIAP.INVENTORY] as Inventory?;
      if (inv == null) return;
      for (final Purchase p in inv.mPurchaseMap.values) {
        if (!packIds.contains(p.mSku) || p.mToken.isEmpty) continue;
        if (await _credit(api, p.mSku, p.mToken) != null) {
          await _consume(p);
        }
      }
    } catch (_) {
      // Offline, Myket not installed, or not logged in: the next visit retries.
    }
  }

  /// Returns the balance when the server accepted the purchase, else null.
  static Future<int?> _credit(ApiClient api, String sku, String token) async {
    try {
      final res = await api.postJson('/api/store/myket', {
        'sku': sku,
        'token': token,
      });
      return (res['balance'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _consume(Purchase p) async {
    try {
      await MyketIAP.consume(purchase: p).timeout(const Duration(seconds: 10));
    } catch (_) {
      // Coins are already credited server-side. The unconsumed purchase is
      // settled by sync() later, and the server answers that as a duplicate.
    }
  }
}
