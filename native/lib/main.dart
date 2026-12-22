import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api_client.dart';
import 'core/error_store.dart';
import 'core/game_audio.dart';
import 'core/theme.dart';
import 'screens/boot_screen.dart';
import 'widgets/ui_kit.dart';
import 'core/strings.dart';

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
    GameAudio.init(prefs);
    await AppLang.init(prefs);
    final api = ApiClient(prefs: prefs);
    runApp(HokmSaraaApp(api: api));
  }, (error, stack) {
    ErrorStore.report(error);
  });
}

class HokmSaraaApp extends StatelessWidget {
  final ApiClient api;
  HokmSaraaApp({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: s('app_title'),
      debugShowCheckedModeBanner: false,
      locale: Locale(AppLang.code),
      supportedLocales: [Locale('fa'), Locale('en')],
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildGameTheme(),
      // Web-sized typography regardless of the phone's accessibility
      // font scale (which otherwise blows up every screen ~2x).
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final scale = mq.textScaler.scale(1).clamp(0.85, 1.15).toDouble();
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(scale)),
          // App-wide text defaults (web parity): Vazirmatn everywhere and
          // never an underline decoration (keyboard spellcheck/composing
          // underlines are additionally disabled on every TextField).
          child: DefaultTextStyle.merge(
            style: const TextStyle(
              color: GameColors.textMain,
              fontFamily: 'Vazirmatn',
              decoration: TextDecoration.none,
              decorationThickness: 0,
            ),
            child: ValueListenableBuilder<String>(
              valueListenable: AppLang.notifier,
              builder: (context, lang, _) => LangScope(
                notifier: AppLang.notifier,
                child: Directionality(
                  textDirection:
                      lang == 'fa' ? TextDirection.rtl : TextDirection.ltr,
                  child: ToastOverlay(
                      child: child ?? const SizedBox.shrink()),
                ),
              ),
              child: child,
            ),
          ),
        );
      },
      home: BootScreen(api: api),
    );
  }
}
