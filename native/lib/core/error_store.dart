import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Last uncaught error, surfaced on the boot screen so release-build
/// crashes can be diagnosed from a screenshot (no console on device).
///
/// Persisted to disk: an error that kills the process used to clear
/// the evidence with it, so by the next launch there was nothing left
/// to read. [load] rehydrates the saved text at boot; a boot that
/// succeeds (reaches home/onboarding) calls [clear].
class ErrorStore {
  static final ValueNotifier<String> notifier = ValueNotifier<String>('');

  static const _key = 'last_boot_error';

  /// Restores the previous session's persisted error, if any.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key) ?? '';
      if (saved.isNotEmpty) notifier.value = saved;
    } catch (_) {}
  }

  /// Drops the persisted error after a successful boot.
  static Future<void> clear() async {
    notifier.value = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }

  static void report(Object error) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    final text = '[$stamp] $error';
    notifier.value = text;
    unawaited(_persist(text));
  }

  static Future<void> _persist(String text) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, text);
    } catch (_) {}
  }
}
