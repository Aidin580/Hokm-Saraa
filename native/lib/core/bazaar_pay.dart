import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_poolakey/flutter_poolakey.dart';

import 'api_client.dart';
import 'store_config.dart';

/// Outcome of a Bazaar purchase attempt, already reduced to what the store UI
/// needs to say.
class BazaarOutcome {
  final bool credited;

  /// '' | 'canceled' | 'unverified' | 'unsupported' | 'error'
  final String reason;
  final int? balance;
  final String? purchaseToken;

  const BazaarOutcome(
    this.credited,
    this.reason, {
    this.balance,
    this.purchaseToken,
  });

  factory BazaarOutcome.ok(int? balance) =>
      BazaarOutcome(true, '', balance: balance);
  factory BazaarOutcome.fail(String reason, {String? token}) =>
      BazaarOutcome(false, reason, purchaseToken: token);
}

/// Café Bazaar in-app billing (flutter_poolakey + POST /api/store/bazaar).
///
/// Dark-launched: [wired] is false unless this build was compiled with
/// `--dart-define=BAZAAR_BILLING_KEY=...` (the panel's RSA key) on Android, so
/// the store keeps using the coin-only path in every build until the panel is
/// configured. Coins are only ever added by the server after it has verified
/// the receipt signature — this class just moves the receipt there.
class BazaarPay {
  static const String billingKey =
      String.fromEnvironment('BAZAAR_BILLING_KEY');

  // Store flavor matters: Myket rule 13 wants its own billing for virtual
  // goods, so a `STORE=myket` build must never reach for the Bazaar gateway
  // even if the billing secret happens to be set.
  static bool get wired =>
      !kIsWeb &&
      Platform.isAndroid &&
      StoreConfig.isBazaar &&
      billingKey.isNotEmpty;

  static bool _connected = false;

  /// Bazaar answers 'not connected' fast, but a device without the Bazaar app
  /// can leave the binder hanging — never let the store wait for it.
  static const Duration _connectTimeout = Duration(seconds: 8);

  static Future<bool> connect() async {
    if (!wired) return false;
    if (_connected) return true;
    final done = Completer<bool>();
    void win(bool v) {
      if (!done.isCompleted) done.complete(v);
    }

    try {
      await FlutterPoolakey.connect(
        billingKey,
        onSucceed: () => win(true),
        onFailed: () => win(false),
        onDisconnected: () => _connected = false,
      );
    } catch (_) {
      win(false);
    }
    _connected = await done.future
        .timeout(_connectTimeout, onTimeout: () => false)
        .catchError((_) => false);
    return _connected;
  }

  /// Full flow for one coin pack: Bazaar sheet → server verification →
  /// consume (packs are consumables, so the same one must stay buyable).
  ///
  /// [payload] is the buyer's public id; it travels inside the signed receipt
  /// and the server refuses a receipt minted for another account.
  static Future<BazaarOutcome> buyPack(
    ApiClient api, {
    required String productId,
    required int payload,
  }) async {
    if (!wired) return BazaarOutcome.fail('unsupported');
    await connect();

    PurchaseInfo info;
    try {
      info = await FlutterPoolakey.purchase(productId, payload: '$payload');
    } on PlatformException catch (e) {
      final text = '${e.code} ${e.message}'.toLowerCase();
      return BazaarOutcome.fail(
        text.contains('cancel') ? 'canceled' : 'error',
      );
    } catch (_) {
      return BazaarOutcome.fail('error');
    }

    if (info.purchaseState != PurchaseState.PURCHASED) {
      return BazaarOutcome.fail('error', token: info.purchaseToken);
    }

    Map<String, dynamic> res;
    try {
      res = await api.postJson('/api/store/bazaar', {
        'data': info.originalJson,
        'signature': info.dataSignature,
      });
    } catch (_) {
      // Not credited (yet). The token is deliberately reported back: the pack
      // stays in the user's Bazaar inventory, and the next sync credits it.
      return BazaarOutcome.fail('unverified', token: info.purchaseToken);
    }

    try {
      await FlutterPoolakey.consume(info.purchaseToken)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Coins are already safe server-side; an unconsumed purchase only means
      // Bazaar may hand back the same receipt on the next attempt, which the
      // idempotency key turns into a no-op.
    }
    return BazaarOutcome.ok((res['balance'] as num?)?.toInt());
  }

  /// Pushes every purchase Bazaar still reports for this user, so a receipt that
  /// never reached us (killed app, offline) is credited and a refunded one is
  /// taken back. The server is idempotent, so this is safe to call often.
  static Future<void> sync(ApiClient api, int payload) async {
    if (!wired) return;
    await connect();
    try {
      final list = await FlutterPoolakey.getAllPurchasedProducts()
          .timeout(const Duration(seconds: 12));
      for (final p in list) {
        if (p.originalJson.isEmpty || p.dataSignature.isEmpty) continue;
        await api.postJson('/api/store/bazaar', {
          'data': p.originalJson,
          'signature': p.dataSignature,
        }).catchError((_) => <String, dynamic>{});
      }
    } catch (_) {
      // No Bazaar, not logged into it, or offline: the next store visit retries.
    }
  }
}
