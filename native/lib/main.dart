import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api_client.dart';
import 'core/error_store.dart';
import 'core/theme.dart';
import 'screens/boot_screen.dart';

Future<void> main() async {
  runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      ErrorStore.report(details.exception);
      FlutterError.presentError(details);
    };
    WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
      ErrorStore.report(error);
      return true;
    };

    final prefs = await SharedPreferences.getInstance();
    final api = ApiClient(prefs: prefs);
    runApp(HokmSaraaApp(api: api));
  }, (error, stack) {
    ErrorStore.report(error);
  });
}

class HokmSaraaApp extends StatelessWidget {
  final ApiClient api;
  const HokmSaraaApp({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'حکم‌سرا',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildGameTheme(),
      home: BootScreen(api: api),
    );
  }
}
