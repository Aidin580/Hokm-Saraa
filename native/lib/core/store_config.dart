import 'package:flutter/foundation.dart';

/// Which marketplace this build is meant for.
///
/// Both stores take the same package (`ir.hokmsara.game`), but their rules are
/// not the same: Myket will not accept an app that points its users at another
/// Android market, and Café Bazaar's `BazaarUpdater` obviously knows nothing
/// about Myket. So the store name, the store page link and the in-app update
/// panel are all compiled per flavor:
///
///     flutter build apk --dart-define=STORE=myket
///
/// Default (no define) stays `bazaar`, so every existing build is unchanged.
class StoreConfig {
  static const String raw = String.fromEnvironment('STORE', defaultValue: 'bazaar');

  // const, so the Bazaar-only strings in strings.dart are compiled out of a
  // Myket build entirely (not just hidden).
  static const bool isBazaar = raw != 'myket';
  static const bool isMyket = !isBazaar;

  /// i18n key of the store's display name.
  static String get nameKey => isBazaar ? 'store_name_bazaar' : 'store_name_myket';

  /// Web page of the game in that store — the fallback when the store app is
  /// not installed (and the only legal target for a store deep link).
  static String get pageUrl => isBazaar
      ? 'https://cafebazaar.ir/app/?id=ir.hokmsara.game'
      : 'https://myket.ir/app/ir.hokmsara.game';

  /// Deep link into the store app itself.
  static String get detailsDeepLink => isBazaar
      ? 'bazaar://details?id=ir.hokmsara.game'
      : 'myket://details?id=ir.hokmsara.game';
}
