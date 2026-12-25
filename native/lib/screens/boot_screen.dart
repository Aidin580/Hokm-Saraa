import 'dart:async';

import 'package:flutter/material.dart';
import '../core/avatar_catalog.dart';
import 'package:video_player/video_player.dart';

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
  VideoPlayerController? _video;
  bool _videoReady = false;
  String? _blocker; // 'maintenance' | 'update' | 'network'
  AppConfig? _cfg;
  bool _started = false;
  String _status = s('n_connecting');
  bool _exitHint = false;

  // splash progress (web Splash: 5s window)
  final Stopwatch _sw = Stopwatch()..start();
  Timer? _splashTimer;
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
    _initVideo();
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

  void _initVideo() {
    // Start the video only after the first frame (logo + static image)
    // is on screen, so a video-layer problem can never blank the launch.
    const disableVideo = bool.fromEnvironment('DISABLE_VIDEO');
    if (disableVideo) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void>.delayed(Duration(milliseconds: 400), () {
        if (!mounted) return;
        try {
          final controller =
              VideoPlayerController.asset('assets/art/bg-coffeehouse.mp4');
          _video = controller;
          controller.initialize().then((_) {
            if (!mounted) return;
            controller.setLooping(true);
            controller.setVolume(0);
            controller.play();
            setState(() => _videoReady = true);
          }).catchError((Object e) {
            ErrorStore.report('video: $e');
          });
        } catch (e) {
          ErrorStore.report('video: $e');
        }
      });
    });
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _video?.dispose();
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
    final video = _video;
    final cw = bgCacheWidth(context);
    return Scaffold(
      backgroundColor: GameColors.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/art/bg-coffeehouse.jpg',
            fit: BoxFit.cover,
            cacheWidth: cw,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) =>
                ColoredBox(color: GameColors.bg),
          ),
          if (_videoReady && video != null && video.value.isInitialized)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: video.value.size.width,
                height: video.value.size.height,
                child: VideoPlayer(video),
              ),
            ),
          // web Splash gradient: from-black/55 via-transparent to-black/75
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x8C000000),
                  Color(0x00000000),
                  Color(0xBF000000),
                ],
                stops: [0, 0.5, 1],
              ),
            ),
          ),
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
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _LogoIn(),
                  SizedBox(height: 14),
                  const _StudioCredit(),
                ],
              ),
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

/// Web GameLogo logoIn (.9s cubic-bezier(.2,.9,.3,1.1)): scale .6
/// rotate -8deg → 1.08/2deg at 60% → 1.
class _LogoIn extends StatelessWidget {
  const _LogoIn();

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 900),
      curve: Cubic(0.2, 0.9, 0.3, 1.1),
      builder: (_, t, child) {
        double scale, rotDeg;
        if (t < 0.6) {
          final k = t / 0.6;
          scale = 0.6 + 0.48 * k;
          rotDeg = -8 + 10 * k;
        } else {
          final k = (t - 0.6) / 0.4;
          scale = 1.08 - 0.08 * k;
          rotDeg = 2 - 2 * k;
        }
        return Opacity(
          opacity: t.clamp(0, 1),
          child: Transform.rotate(
            angle: rotDeg * 3.14159 / 180,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: Image.asset(
        'assets/art/logo.webp',
        width: 300,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => SizedBox.shrink(),
      ),
    );
  }
}

/// Studio mark under the game logo: fades in once the logo lands —
/// small enough to read as a credit, not a banner.
class _StudioCredit extends StatelessWidget {
  const _StudioCredit();

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 1500),
      curve: Curves.easeOut,
      builder: (_, t, child) {
        final k = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
        return Opacity(
          opacity: k,
          child: Transform.translate(
              offset: Offset(0, 8 * (1 - k)), child: child),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/art/studio_ajdara.png',
            height: 40,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => SizedBox.shrink(),
          ),
          SizedBox(width: 9),
          Text(
            s('studio_name'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: GameColors.gold,
              shadows: [
                Shadow(color: Color(0xCC000000), blurRadius: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
