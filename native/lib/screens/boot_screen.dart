import 'dart:async';

import 'package:flutter/material.dart';
import '../core/avatar_catalog.dart';

import '../core/api_client.dart';
import '../core/error_store.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';
import 'home_screen.dart';
import 'onboarding_screen.dart';
import '../core/strings.dart';

/// Splash + session bootstrap, mirroring web Boot (src/components/screens/Boot.tsx):
/// fetch /api/config (maintenance / forced-update blockers), then restore
/// the session from the stored token or the locally cached profile.
class BootScreen extends StatefulWidget {
  final ApiClient api;
  BootScreen({super.key, required this.api});

  @override
  State<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<BootScreen> {
  String? _blocker; // 'maintenance' | 'update' | 'network'
  AppConfig? _cfg;
  bool _started = false;
  String _status = s('n_connecting');
  bool _exitHint = false;

  // splash progress (web Splash: 5s window)
  final Stopwatch _sw = Stopwatch()..start();
  Timer? _splashTimer;

  // Studio splash phase: the mark fades in soft, holds briefly,
  // then fades out soft; loading then continues without it.
  bool _showStudioPhase = true;
  Timer? _studioTimer;
  double _pct = 0;
  int _tip = 0;

  List<String> get _tips => [
    s('loadTip1'),
    s('loadTip2'),
    s('loadTip3'),
  ];

  @override
  void initState() {
    super.initState();
    // Background music already on the loading screen.
    GameAudio.syncMusic();
    _splashTimer = Timer.periodic(Duration(milliseconds: 80), (_) {
      if (!mounted) return;
      final e = _sw.elapsedMilliseconds;
      setState(() {
        _pct = (e / 5000 * 100).clamp(0, 100);
        _tip = (e / (5000 / 3)).floor().clamp(0, 2);
      });
    });
    _studioTimer = Timer(Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _showStudioPhase = false);
    });
    _start();
    // First-run smoothness: decode the art the first screens need
    // and run warm-up frames during the splash, so onboarding /
    // home / first-match entrance animations don't stutter on
    // their first display (image-decode + shader-compile jank).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      const assets = [
        'assets/art/logo.webp',
        'assets/art/studio_ajdara.png',
        'assets/cardbacks/cb_classic.webp',
        'assets/cardfronts/cb_classic.webp',
      ];
      for (final a in assets) {
        precacheImage(AssetImage(a), context);
      }
      // Classic deck faces (52): decode during the splash so the
      // first hand fans in without hitches.
      for (final su in ['S', 'H', 'D', 'C']) {
        for (var r = 2; r <= 14; r++) {
          precacheImage(
              AssetImage('assets/cards/classic/$su$r.webp'), context);
        }
      }
      // Bg precached at the exact resize GameBackground displays
      // with (bgCacheWidth). A plain precache misses that cache
      // key, so the resized variant would decode — and hitch —
      // on first show instead of during the splash.
      precacheImage(
          ResizeImage(AssetImage('assets/art/bg-coffeehouse.jpg'),
              width: bgCacheWidth(context)),
          context);
      precacheImage(AssetImage(avatarAsset('av_cyrus')), context);
      precacheImage(AssetImage(avatarAsset('av_tiger')), context);
      final fr = frameAsset('fr_basic');
      if (fr != null) precacheImage(AssetImage(fr), context);
      for (var i = 0; i < 3; i++) {
        WidgetsBinding.instance.scheduleWarmUpFrame();
      }
    });
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _studioTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    final api = widget.api;

    AppConfig cfg;
    try {
      setState(() => _status = s('n_connecting'));
      cfg = await api.fetchConfig();
    } catch (_) {
      if (!mounted) return;
      _enterOfflineOrOnboarding();
      return;
    }
    if (!mounted) return;
    setState(() {
      _cfg = cfg;
      _status = s('checking_version');
    });

    if (cfg.maintenance) {
      setState(() => _blocker = 'maintenance');
      return;
    }
    if (cfg.updateRequired) {
      setState(() => _blocker = 'update');
      return;
    }

    if (api.token != null && api.token!.isNotEmpty) {
      try {
        setState(() => _status = s('signing_in'));
        final result = await api.fetchMe();
        if (!mounted) return;
        if (!await _waitMinSplash()) return;
        _goHome(result.me, result.unread, online: true, cfg: cfg);
        return;
      } on ApiException catch (e) {
        if (e.status == 401) {
          await api.setToken(null);
          if (!mounted) return;
          if (!await _waitMinSplash()) return;
          _goOnboarding(cfg);
          return;
        }
        if (!mounted) return;
        _enterOfflineOrOnboarding(cfg: cfg);
        return;
      } catch (_) {
        if (!mounted) return;
        _enterOfflineOrOnboarding(cfg: cfg);
        return;
      }
    }

    _enterOfflineOrOnboarding(cfg: cfg);
  }

  /// Waits until the splash has been up for its full 5s window
  /// (web Splash parity) before routing onward. Returns false if
  /// this screen went away meanwhile.
  Future<bool> _waitMinSplash() async {
    final remaining = 5000 - _sw.elapsedMilliseconds;
    if (remaining > 0) {
      await Future.delayed(Duration(milliseconds: remaining));
    }
    return mounted;
  }

  Future<void> _enterOfflineOrOnboarding({AppConfig? cfg}) async {
    final cached = widget.api.readCachedMe();
    final effectiveCfg = cfg ?? _cfg;
    // Full 5s loading before routing onward; the network blocker
    // (no config and no cached profile) shows immediately instead.
    if (cached != null || effectiveCfg != null) {
      if (!await _waitMinSplash()) return;
    }
    if (cached != null) {
      _goHome(cached, 0, online: false, cfg: effectiveCfg);
    } else if (effectiveCfg == null) {
      setState(() => _blocker = 'network');
      _started = false;
    } else {
      _goOnboarding(effectiveCfg);
    }
  }

  void _goHome(Me me, int unread, {required bool online, AppConfig? cfg}) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          api: widget.api,
          me: me,
          unread: unread,
          cfg: cfg,
          online: online,
        ),
      ),
    );
  }

  void _goOnboarding(AppConfig cfg) {
    // Capture the NavigatorState itself: by the time onboarding calls
    // onDone, this BootScreen route has already been replaced and
    // disposed, so Navigator.of(context) here would throw on a
    // defunct element and strand the user on the onboarding screen
    // (token already saved, hence relaunch "worked").
    final navigator = Navigator.of(context);
    navigator.pushReplacement(
      MaterialPageRoute(
        builder: (_) => OnboardingScreen(
          api: widget.api,
          onDone: (me) => navigator.pushReplacement(
            MaterialPageRoute(
              builder: (_) => HomeScreen(
                api: widget.api,
                me: me,
                unread: 0,
                cfg: cfg,
                online: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // First thing on launch: a plain black page with the studio
    // mark centered (Unity-style splash). The boot work below runs
    // over it (progress stays at the bottom); the coffeehouse art
    // appears on the screens after this one.
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            child: _blocker == null
                ? _buildSplash()
                : _buildBlocker(_blocker!),
          ),
          // App version pinned to the bottom-left corner (always
          // visible on splash and blocker screens).
          Positioned(
            left: 14,
            bottom: 12 + MediaQuery.paddingOf(context).bottom,
            child: Text('v$appVersion',
                style:
                    TextStyle(fontSize: 11, color: Color(0x8CFFFFFF))),
          ),
        ],
      ),
    );
  }

  Widget _buildSplash() {
    final label = _pct >= 100 ? _status : _tips[_tip];
    return Column(
      children: [
        Expanded(
          child: Center(
            child: AnimatedOpacity(
              opacity: _showStudioPhase ? 1 : 0,
              duration: Duration(milliseconds: 650),
              curve: Curves.easeInOut,
              child: _StudioSplashMark(),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 48),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 320),
            child: Column(
              children: [
                Text(
                  label,
                  key: ValueKey<String>(label),
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: GameColors.gold),
                ),
                SizedBox(height: 8),
                Container(
                  height: 14,
                  padding: EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Color(0x8C000000),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                        color: GameColors.gold.withAlpha(179), width: 1),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: _pct / 100,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [Color(0xFFB9812A), Color(0xFFF7D27C)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                  color: Color(0xB3F7D27C),
                                  blurRadius: 10),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text('${_pct.floor()}%',
                      style: TextStyle(
                          fontSize: 12, color: Color(0x99FFFFFF))),
                ),
                ValueListenableBuilder<String>(
                  valueListenable: ErrorStore.notifier,
                  builder: (_, message, ___) => message.isEmpty
                      ? SizedBox.shrink()
                      : Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            message,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Colors.redAccent, fontSize: 11),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _blockerPanel({
    required String icon,
    required String title,
    required String body,
    required List<Widget> actions,
  }) {
    return Center(
      child: PopIn(
        child: Container(
          width: double.infinity,
          margin: EdgeInsets.symmetric(horizontal: 24),
          constraints: BoxConstraints(maxWidth: 384),
          padding: EdgeInsets.all(24),
          decoration: panelDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(icon, style: TextStyle(fontSize: 48)),
              SizedBox(height: 12),
              Text(title,
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text(body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 14, color: Color(0xB3FFFFFF), height: 1.7)),
              SizedBox(height: 20),
              for (var i = 0; i < actions.length; i++) ...[
                actions[i],
                if (i < actions.length - 1) SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBlocker(String kind) {
    final cached = widget.api.readCachedMe();
    final canOffline = cached != null;
    if (kind == 'update') {
      final urls = _cfg?.storeUrls ?? <String, String>{};
      return _blockerPanel(
        icon: '⬆️',
        title: s('updateTitle'),
        body: s('updateBody'),
        actions: [
          GameButton.gold(
            expand: true,
            onPressed: urls['cafebazaar'] == null
                ? null
                : () => openExternalUrl(urls['cafebazaar']!),
            child: Text(s('update_bazaar')),
          ),
          GameButton.green(
            expand: true,
            onPressed: urls['myket'] == null
                ? null
                : () => openExternalUrl(urls['myket']!),
            child: Text(s('update_myket')),
          ),
          GameButton.ghost(
            expand: true,
            onPressed: canOffline
                ? () => _goHome(cached!, 0, online: false, cfg: _cfg)
                : null,
            child: Text(s('enterOffline')),
          ),
        ],
      );
    }
    if (kind == 'maintenance') {
      return _blockerPanel(
        icon: '🛠️',
        title: s('under_maintenance'),
        body: s('server_maint'),
        actions: [
          GameButton.ghost(
            expand: true,
            onPressed: () {
              setState(() {
                _blocker = null;
                _started = false;
                _sw.reset();
              });
              _start();
            },
            child: Text(s('retry_btn')),
          ),
        ],
      );
    }
    // network
    return _blockerPanel(
      icon: '📡',
      title: s('err_network'),
      body: canOffline
          ? s('noInternetBody')
          : s('offlineNoAccount'),
      actions: [
        GameButton.gold(
          expand: true,
          onPressed: canOffline
              ? () => _goHome(cached!, 0, online: false, cfg: _cfg)
              : null,
          child: Text(s('enterOffline')),
        ),
        GameButton.ghost(
          expand: true,
          onPressed: () => setState(() => _exitHint = true),
          child: Text(s('exitGame')),
        ),
        if (_exitHint)
          Text(s('exitHint'),
              style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF))),
      ],
    );
  }
}

/// Studio splash mark: the emblem large and centered on black
/// (Unity-style first screen), gently fading/scaling in.
class _StudioSplashMark extends StatelessWidget {
  const _StudioSplashMark();

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final w = MediaQuery.sizeOf(context).width;
    final emblemW = w * 0.52 > 230 ? 230.0 : w * 0.52;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 900),
      curve: Curves.easeOut,
      builder: (_, t, child) {
        final k = t.clamp(0.0, 1.0);
        return Opacity(
          opacity: k,
          child: Transform.scale(scale: 0.92 + 0.08 * k, child: child),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/art/studio_ajdara.png',
            width: emblemW,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => SizedBox.shrink(),
          ),
          SizedBox(height: 18),
          Text(
            s('studio_name'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: GameColors.gold,
            ),
          ),
        ],
      ),
    );
  }
}
