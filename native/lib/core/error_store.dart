import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Last uncaught error, surfaced on the boot screen so release-build
/// crashes can be diagnosed from a screenshot (no console on device).
///
/// Persisted to disk so evidence survives a process kill within
/// the session; the next boot wipes it (see boot_screen initState)
/// instead of resurfacing a previous session's error at login.
class ErrorStore {
  static final ValueNotifier<String> notifier = ValueNotifier<String>('');

  static const _key = 'last_boot_error';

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
