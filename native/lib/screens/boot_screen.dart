import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../core/avatar_catalog.dart';
import '../core/shop_catalog.dart';

import '../core/api_client.dart';
import '../core/error_store.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/store_config.dart';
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

  // Studio splash phase (before loading, not part of it): empty
  // black beat ~0.5s, mark fades in long, holds briefly, then
  // crossfades out into the loading page, which gets its own
  // full progress window.
  bool _showStudioPhase = true;
  Timer? _studioTimer;
  // Animated coffeehouse background on the loading page (the
  // still JPG underneath posters until the video is ready).
  VideoPlayerController? _video;
  bool _videoReady = false;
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
    // Wipe any persisted error from a previous session: resurfacing
    // it here made a stale pre-banner-removal StandardBanner error
    // look like a fresh login failure (device report). Errors from
    // THIS session still report live and persist for diagnostics.
    unawaited(ErrorStore.clear());
    // Background music already on the loading screen.
    GameAudio.syncMusic();
    _splashTimer = Timer.periodic(Duration(milliseconds: 80), (_) {
      if (!mounted) return;
      final e = _sw.elapsedMilliseconds;
      // Loading progress runs only in the loading phase (after the
      // studio splash crossfade): 0% at 2.5s, full at 7.0s.
      final loadE = e - 2500;
      setState(() {
        _pct = loadE <= 0 ? 0 : (loadE / 4500 * 100).clamp(0, 100);
        _tip = loadE <= 0 ? 0 : (loadE / 1500).floor().clamp(0, 2);
      });
    });
    _studioTimer = Timer(Duration(milliseconds: 1900), () {
      if (mounted) setState(() => _showStudioPhase = false);
    });
    // Animated coffeehouse background for the loading page. The
    // still JPG underneath posters until the video is ready, so a
    // video-layer problem can never blank the launch.
    const disableVideo = bool.fromEnvironment('DISABLE_VIDEO');
    if (!disableVideo) {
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
    _start();
    // First-run smoothness: decode the art the first screens need
    // and run warm-up frames during the splash, so onboarding /
    // home / first-match entrance animations don't stutter on
    // their first display (image-decode + shader-compile jank).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Studio emblem FIRST and at its display resize: the splash
      // mark gates on this exact cache entry, so its decode must
      // not queue behind the card-face decodes below (that queue
      // is what made the logo land ~1s after the studio name on
      // slower devices). Replaces the old full-size precache.
      final mw = MediaQuery.sizeOf(context).width;
      final mh = MediaQuery.sizeOf(context).height;
      // Height cap too: short freeform windows must keep the
      // emblem + studio name column on screen.
      final capW = mh * 0.55 > 230 ? 230.0 : mh * 0.55;
      final emblemW = mw * 0.52 > capW ? capW : mw * 0.52;
      precacheImage(
        ResizeImage(const AssetImage('assets/art/studio_ajdara.png'),
            width: (emblemW * MediaQuery.of(context).devicePixelRatio)
                .round()),
        context,
      );
      const assets = [
        'assets/art/logo.webp',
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
      // Shop previews: warm the decodes during the splash so the
      // first shop scroll doesn't decode most assets cold (which
      // read as severe image noise while scrolling).
      final dpr = MediaQuery.of(context).devicePixelRatio;
      for (final item in catalog) {
        switch (item.type) {
          case 'avatar':
            precacheImage(
                ResizeImage(AssetImage(avatarAsset(item.id)),
                    width: (84 * dpr).round()),
                context);
            break;
          case 'badge':
            precacheImage(
                ResizeImage(AssetImage('assets/badges/${item.id}.webp'),
                    width: (84 * dpr).round()),
                context);
            break;
          case 'cardback':
            precacheImage(
                ResizeImage(AssetImage('assets/cardbacks/${item.id}.webp'),
                    width: (132 * 0.66 * dpr).round()),
                context);
            precacheImage(
                AssetImage('assets/cardfronts/${item.id}.webp'), context);
            break;
          case 'frame':
            final fp = frameAsset(item.id);
            if (fp != null) precacheImage(AssetImage(fp), context);
            break;
        }
      }
      for (var i = 0; i < 3; i++) {
        WidgetsBinding.instance.scheduleWarmUpFrame();
      }
    });
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _studioTimer?.cancel();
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

  /// Waits until the studio splash + loading windows have run
  /// their course (2.5s splash/crossfade + 4.5s loading = 7s)
  /// before routing onward. Returns false if this screen went
  /// away meanwhile.
  Future<bool> _waitMinSplash() async {
    final remaining = 7000 - _sw.elapsedMilliseconds;
    if (remaining > 0) {
      await Future.delayed(Duration(milliseconds: remaining));
    }
    return mounted;
  }

  Future<void> _enterOfflineOrOnboarding({AppConfig? cfg}) async {
    final cached = widget.api.readCachedMe();
    final effectiveCfg = cfg ?? _cfg;
    // Full splash+loading before routing onward; the network blocker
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
    // Boot succeeded: the persisted boot error has been served.
    unawaited(ErrorStore.clear());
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
    // Boot succeeded: the persisted boot error has been served.
    unawaited(ErrorStore.clear());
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
                style: TextStyle(
                    fontSize: (MediaQuery.sizeOf(context).width * 0.028)
                        .clamp(9.5, 11.0),
                    color: Color(0x8CFFFFFF))),
          ),
        ],
      ),
    );
  }

  Widget _buildSplash() {
    final label = _pct >= 100 ? _status : _tips[_tip];
    final cw = bgCacheWidth(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Loading page (fades in as the studio mark fades out):
        // coffeehouse art + game logo + progress. No studio name
        // here — that only belongs to the splash before it.
        AnimatedOpacity(
          opacity: _showStudioPhase ? 0 : 1,
          duration: Duration(milliseconds: 600),
          curve: Curves.easeInOut,
          child: Stack(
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
              if (_videoReady && _video != null && _video!.value.isInitialized)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: _video!.value.size.width,
                    height: _video!.value.size.height,
                    child: VideoPlayer(_video!),
                  ),
                ),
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
              Column(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(
                            top: MediaQuery.paddingOf(context).top + 40),
                        // Keyed by phase so the logo entrance replays
                        // as the loading page fades in.
                        child: _LogoIn(
                            key: ValueKey(_showStudioPhase
                                ? 'studio'
                                : 'loading')),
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
                                fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                                    .clamp(12.0, 14.0),
                                fontWeight: FontWeight.bold,
                                color: GameColors.gold),
                          ),
                          SizedBox(height: 8),
                          Container(
                            height: (MediaQuery.sizeOf(context).width * 0.036)
                                .clamp(11.0, 14.0),
                            padding: EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Color(0x8C000000),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                  color: GameColors.gold.withAlpha(179),
                                  width: 1),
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
                                        colors: [
                                          Color(0xFFB9812A),
                                          Color(0xFFF7D27C)
                                        ],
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
                                    fontSize: (MediaQuery.sizeOf(context).width * 0.031)
                                        .clamp(10.5, 12.0),
                                    color: Color(0x99FFFFFF))),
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
                                          color: Colors.redAccent,
                                          fontSize: (MediaQuery.sizeOf(context).width * 0.028)
                                              .clamp(9.5, 11.0)),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        // Studio splash page: black + centered mark, fades out soft
        // into the loading page above (crossfade).
        AnimatedOpacity(
          opacity: _showStudioPhase ? 1 : 0,
          duration: Duration(milliseconds: 600),
          curve: Curves.easeInOut,
          child: Center(child: _StudioSplashMark()),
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
    // Scrollable centering: on short windows / huge font scales
    // the panel scrolls instead of overflowing the screen.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: PopIn(
              child: Container(
          width: double.infinity,
          margin: EdgeInsets.symmetric(horizontal: 24),
          constraints: BoxConstraints(maxWidth: 384),
          padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.062)
                .clamp(16.0, 24.0)),
          decoration: panelDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(icon,
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(context).width * 0.123)
                          .clamp(38.0, 48.0))),
              SizedBox(height: 12),
              Text(title,
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(context).width * 0.051)
                          .clamp(16.0, 20.0),
                      fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text(body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                          .clamp(12.0, 14.0),
                      color: Color(0xB3FFFFFF),
                      height: 1.7)),
              SizedBox(height: 20),
              for (var i = 0; i < actions.length; i++) ...[
                actions[i],
                if (i < actions.length - 1) SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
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
          // One store per build: Myket rejects an app that points its users at
          // another marketplace (and vice versa), so the forced-update panel only
          // ever offers the store this flavor was published to.
          if (StoreConfig.isBazaar)
            GameButton.gold(
              expand: true,
              onPressed: urls['cafebazaar'] == null
                  ? null
                  : () => openExternalUrl(urls['cafebazaar']!),
              child: Text(s('update_bazaar')),
            ),
          if (StoreConfig.isMyket)
            GameButton.gold(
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
              style: TextStyle(
                  fontSize: (MediaQuery.sizeOf(context).width * 0.031)
                      .clamp(10.5, 12.0),
                  color: Color(0x99FFFFFF))),
      ],
    );
  }
}

/// Web GameLogo logoIn (.9s cubic-bezier(.2,.9,.3,1.1)): scale .6
/// rotate -8deg -> 1.08/2deg at 60% -> 1. Restored for the loading
/// page (phase-keyed in _buildSplash so the entrance replays when
/// the loading page fades in).
class _LogoIn extends StatelessWidget {
  const _LogoIn({super.key});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Cap by both window axes: a wide-but-short freeform popup
    // must not let the 300dp logo overlap the progress block.
    final mq = MediaQuery.sizeOf(context);
    final byW = mq.width * 0.85;
    final byH = mq.height * 0.45;
    final logoW = byW > 300 ? 300.0 : (byH < byW ? byH : byW);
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
      child: RepaintBoundary(
        child: Image.asset(
          'assets/art/logo.webp',
          width: logoW,
          cacheWidth: (logoW * MediaQuery.of(context).devicePixelRatio).round(),
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Studio splash mark: the emblem large and centered on black
/// (Unity-style first screen), gently fading/scaling in.
class _StudioSplashMark extends StatefulWidget {
  const _StudioSplashMark();

  @override
  State<_StudioSplashMark> createState() => _StudioSplashMarkState();
}

class _StudioSplashMarkState extends State<_StudioSplashMark> {
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    // Empty black beat first (~0.5s), then the emblem + studio
    // name fade in TOGETHER with a long, weighty fade. The gate
    // is the emblem decode itself: the fade never starts before
    // the precached variant is ready, so the name can never
    // precede the dragon (device report: the old 800ms fallback
    // raced slower decodes and faded the text in over a still-
    // decoding emblem). The beat only delays a fast decode; the
    // studio window — and total splash time — is unchanged.
    final w = MediaQuery.sizeOf(context).width;
    final mh = MediaQuery.sizeOf(context).height;
    final capW = mh * 0.55 > 230 ? 230.0 : mh * 0.55;
    final emblemW = w * 0.52 > capW ? capW : w * 0.52;
    final cacheW =
        (emblemW * MediaQuery.of(context).devicePixelRatio).round();
    final started = DateTime.now();
    precacheImage(
      ResizeImage(const AssetImage('assets/art/studio_ajdara.png'),
          width: cacheW),
      context,
    ).whenComplete(() {
      if (!mounted) return;
      final waitMs =
          500 - DateTime.now().difference(started).inMilliseconds;
      if (waitMs <= 0) {
        setState(() => _ready = true);
      } else {
        Future<void>.delayed(Duration(milliseconds: waitMs), () {
          if (mounted) setState(() => _ready = true);
        });
      }
    });
    // Safety net only, for a pathologically hanging decode: start
    // the fade anyway (reserved size + gaplessPlayback keep it
    // graceful) instead of holding black into the crossfade.
    Future<void>.delayed(const Duration(milliseconds: 1000), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final w = MediaQuery.sizeOf(context).width;
    final mh = MediaQuery.sizeOf(context).height;
    final capW = mh * 0.55 > 230 ? 230.0 : mh * 0.55;
    final emblemW = w * 0.52 > capW ? capW : w * 0.52;
    // PNG is 659x648: reserve the decoded size up front so the
    // column can't shift when the emblem lands.
    final emblemH = emblemW * 648 / 659;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: _ready ? 1 : 0),
      // Long, soft fade so the dragon lands with weight (device
      // request) — starts after the ~0.5s empty beat, fully in by
      // ~1.5s, still inside the 1900ms studio window.
      duration: Duration(milliseconds: 1000),
      curve: Curves.easeInOut,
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
          RepaintBoundary(
            child: Image.asset(
              'assets/art/studio_ajdara.png',
              width: emblemW,
              height: emblemH,
              fit: BoxFit.contain,
              cacheWidth: (emblemW * MediaQuery.of(context).devicePixelRatio).round(),
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => SizedBox(width: emblemW, height: emblemH),
            ),
          ),
          SizedBox(height: 18),
          Text(
            s('studio_name'),
            style: TextStyle(
              fontSize: (MediaQuery.sizeOf(context).width * 0.056)
                  .clamp(18.0, 22.0),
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
