import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapsell_plus/tapsell_plus.dart';

import 'core/ad_config.dart';
import 'core/api_client.dart';
import 'core/error_store.dart';
import 'core/game_audio.dart';
import 'core/theme.dart';
import 'core/update_service.dart';
import 'screens/boot_screen.dart';
import 'widgets/ui_kit.dart';
import 'core/strings.dart';

Future<void> main() async {
  runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Portrait only - the table is portrait-shaped and landscape
    // auto-rotation mid-hand only ever got in the way (device
    // report: lock the screen vertical).
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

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
    // Music from the very start (loading/boot screen), not only Home.
    GameAudio.syncMusic();
    // Tapsell Plus: initialize with the panel app key and grant ad
    // consent up-front (the game's default, as in the Tapsell
    // sample) — no extra data collection is introduced.
    // Fire-and-forget: boot must not block on the ad SDK.
    unawaited(TapsellPlus.instance.initialize(AdConfig.appKey));
    unawaited(TapsellPlus.instance.setGDPRConsent(true));
    await AppLang.init(prefs);
    final api = ApiClient(prefs: prefs);
    // Real versionName before the first /config call (updateRequired reads it).
    await UpdateService.instance.syncAppVersion();
    runApp(HokmSaraaApp(api: api));
  }, (error, stack) {
    ErrorStore.report(error);
  });
}

class HokmSaraaApp extends StatefulWidget {
  final ApiClient api;
  HokmSaraaApp({super.key, required this.api});

  @override
  State<HokmSaraaApp> createState() => _HokmSaraaAppState();
}

/// Keeps the background music alive across the whole app: every page
/// push/pop re-runs the idempotent, serialized music sync. Previously
/// syncMusic was only called from Home.initState (once, ever), so
/// after anything paused the player (an SFX stealing Android audio
/// focus, backgrounding) the music stayed dead on every later page
/// until the user toggled it off/on in Settings.
class _MusicRouteObserver extends RouteObserver<PageRoute<dynamic>> {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    GameAudio.syncMusic();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    GameAudio.syncMusic();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    GameAudio.syncMusic();
  }
}

final _musicRouteObserver = _MusicRouteObserver();

class _HokmSaraaAppState extends State<HokmSaraaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      GameAudio.resumeMusic();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Music only while the game is in the foreground: leaving
      // the app (Home / app switcher / screen off) pauses it
      // instead of playing on in the background until force-close.
      GameAudio.suspendMusic();
    }
  }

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
      navigatorObservers: [_musicRouteObserver],
      home: BootScreen(api: widget.api),
    );
  }
}
