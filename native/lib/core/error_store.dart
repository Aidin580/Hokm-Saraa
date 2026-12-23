import 'package:flutter/foundation.dart';

/// Last uncaught error, surfaced on the boot screen so release-build
/// crashes can be diagnosed from a screenshot (no console on device).
class ErrorStore {
  static final ValueNotifier<String> notifier = ValueNotifier<String>('');

  static void report(Object error) {
    notifier.value = error.toString();
  }
}
