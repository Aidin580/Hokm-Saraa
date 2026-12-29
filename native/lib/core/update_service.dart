import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'store_config.dart';

/// Which update situation the device reports, mirroring the four answers of
/// Bazaar's `getNewVersionState` plus the states this app needs around them.
enum UpdateStatus {
  /// Not an Android device (or a build without the updater channel).
  unsupported,

  /// Nothing asked yet.
  idle,

  /// A check is in flight.
  checking,

  /// The installed build is the newest one Bazaar knows.
  latest,

  /// A newer version exists and is not downloaded yet.
  available,

  /// Bazaar has the newer APK downloaded; only the install is left (typical on
  /// MIUI, which blocks installs the user never touched).
  downloaded,

  /// The check failed: Bazaar is missing, offline, or the package/signature
  /// pair does not match the published one.
  unknown,
}

/// Whether Bazaar's daily auto-update is on for this app.
enum AutoUpdateStatus { unknown, enabled, disabled, unsupported }

class UpdateInfo {
  final UpdateStatus status;
  final String installedVersion;
  final int installedCode;
  final AutoUpdateStatus auto;
  final String? error;

  const UpdateInfo({
    this.status = UpdateStatus.idle,
    this.installedVersion = '',
    this.installedCode = 0,
    this.auto = AutoUpdateStatus.unknown,
    this.error,
  });

  /// True when there is something the user can act on — the gear badge.
  bool get hasUpdate =>
      status == UpdateStatus.available || status == UpdateStatus.downloaded;

  /// The section is pointless on iOS/web builds and on a capacitor flavor.
  bool get visible => status != UpdateStatus.unsupported;

  UpdateInfo copyWith({
    UpdateStatus? status,
    String? installedVersion,
    int? installedCode,
    AutoUpdateStatus? auto,
    String? error,
  }) {
    return UpdateInfo(
      status: status ?? this.status,
      installedVersion: installedVersion ?? this.installedVersion,
      installedCode: installedCode ?? this.installedCode,
      auto: auto ?? this.auto,
      error: error ?? this.error,
    );
  }
}

/// Bridge to the `hokm_saraa/updater` channel (Cafe Bazaar BazaarUpdater SDK).
///
/// Everything here is best-effort: no call may throw at a screen, because an
/// absent Bazaar app, a hung binder or a web build has to degrade into "open
/// the store page yourself", never into a dead button.
class UpdateService {
  UpdateService._();

  static final UpdateService instance = UpdateService._();

  static const MethodChannel _updater = MethodChannel('hokm_saraa/updater');
  static const MethodChannel _url = MethodChannel('hokm_saraa/url');

  /// The store page of the game — the fallback when the store client app
  /// cannot be reached. Flavor-aware: a Myket build never links to Bazaar.

  static const Duration _timeout = Duration(seconds: 8);

  /// Binder round-trips are cheap but the user does not need a new answer every
  /// time they open Settings.
  static const Duration _cooldown = Duration(minutes: 10);

  final ValueNotifier<UpdateInfo> info = ValueNotifier<UpdateInfo>(
    const UpdateInfo(),
  );

  DateTime? _lastCheck;
  bool _busy = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Sets the global [appVersion] from the package the OS actually installed.
  ///
  /// Called once in `main()` before the first request: the server compares
  /// `x-app-version` with the minimum supported version to decide
  /// `updateRequired`, so a stale hardcoded literal would silently disable the
  /// forced-update gate on every build after the first. Short timeout — boot
  /// never waits on it.
  Future<void> syncAppVersion() async {
    try {
      final r = await _updater
          .invokeMethod('packageInfo')
          .timeout(const Duration(seconds: 2));
      if (r is! Map) return;
      final name = (r['versionName'] ?? '') as String;
      if (name.isEmpty) return;
      appVersion = name;
      info.value = info.value.copyWith(
        installedVersion: name,
        installedCode: (r['versionCode'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      // No channel (web/capacitor flavor) — keep the literal.
    }
  }

  /// Reads the installed version, then asks Bazaar for the update state.
  /// [force] skips the cooldown (the "check again" button).
  Future<void> refresh({bool force = false}) async {
    // BazaarUpdater is a Café Bazaar product; on a Myket build the panel
    // shrinks to a plain store-page link instead (see StoreConfig).
    if (!StoreConfig.isBazaar) {
      info.value = info.value.copyWith(status: UpdateStatus.unsupported);
      return;
    }
    if (!_isAndroid) {
      info.value = info.value.copyWith(status: UpdateStatus.unsupported);
      return;
    }
    if (_busy) return;
    if (!force &&
        _lastCheck != null &&
        DateTime.now().difference(_lastCheck!) < _cooldown) {
      return;
    }
    _busy = true;
    info.value = info.value.copyWith(status: UpdateStatus.checking);
    try {
      final pkg = await _invoke(_updater, 'packageInfo');
      if (pkg is Map) {
        info.value = info.value.copyWith(
          installedVersion: (pkg['versionName'] ?? '') as String,
          installedCode: (pkg['versionCode'] as num?)?.toInt() ?? 0,
        );
      }
      final r = await _invoke(_updater, 'check');
      _lastCheck = DateTime.now();
      info.value = info.value.copyWith(
        status: _statusOf(r),
        error: r is Map ? r['error'] as String? : null,
      );
    } catch (e) {
      _lastCheck = DateTime.now();
      info.value = info.value.copyWith(
        status: UpdateStatus.unknown,
        error: '$e',
      );
    } finally {
      _busy = false;
    }
  }

  UpdateStatus _statusOf(Object? r) {
    if (r is! Map) return UpdateStatus.unknown;
    switch (r['state'] as String?) {
      case 'latest':
        return UpdateStatus.latest;
      case 'available':
        return UpdateStatus.available;
      case 'downloaded':
        return UpdateStatus.downloaded;
      default:
        return UpdateStatus.unknown;
    }
  }

  /// Starts the update. A downloaded-but-not-installed build goes straight to
  /// Bazaar's install sheet, everything else to its update page.
  /// Returns whether a Bazaar/web screen actually opened for the user.
  Future<bool> startUpdate() async {
    if (!_isAndroid) {
      await openStorePage();
      return false;
    }
    if (info.value.status == UpdateStatus.downloaded) {
      final r = await _invoke(_updater, 'installDownloaded');
      if (r is Map && r['ok'] == true) return true;
      // Bazaar refused the file it holds (or could not open its window):
      // the documented fallback is the normal update flow.
    }
    final r = await _invoke(_updater, 'update');
    if (r is Map && r['ok'] == true) {
      // The download/install leaves the app; re-check on the next launch.
      _lastCheck = null;
      return true;
    }
    return openStorePage();
  }

  /// The game's store page for this build's flavor.
  static String get storePageUrl => StoreConfig.pageUrl;

  /// Opens the game's store page — the fallback that always works, because the
  /// native side answers it with a plain ACTION_VIEW (store app when installed,
  /// browser when not).
  Future<bool> openStorePage() async {
    try {
      final opened =
          await _url.invokeMethod<bool>('open', storePageUrl).timeout(_timeout);
      return opened == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshAuto() async {
    if (!_isAndroid) return;
    final r = await _invoke(_updater, 'autoState');
    if (r is! Map) return;
    info.value = info.value.copyWith(
      auto: switch (r['state'] as String?) {
        'enabled' => AutoUpdateStatus.enabled,
        'disabled' => AutoUpdateStatus.disabled,
        'unsupported' => AutoUpdateStatus.unsupported,
        _ => AutoUpdateStatus.unknown,
      },
      error: r['error'] as String?,
    );
  }

  /// Opens the Bazaar page where auto-update is switched on for our app.
  Future<bool> enableAutoUpdate() async {
    final r = await _invoke(_updater, 'enableAutoUpdate');
    return r is Map && r['ok'] == true;
  }

  Future<Object?> _invoke(MethodChannel ch, String method) async {
    try {
      return await ch.invokeMethod(method).timeout(_timeout);
    } catch (_) {
      // MissingPluginException (older build, web), TimeoutException
      // (Bazaar not answering) — reported as "unknown", never as a crash.
      return null;
    }
  }
}
