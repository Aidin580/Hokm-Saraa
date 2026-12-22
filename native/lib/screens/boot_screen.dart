import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/api_client.dart';
import '../core/error_store.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'home_screen.dart';
import 'onboarding_screen.dart';

/// Splash + session bootstrap, mirroring web Boot (src/components/screens/Boot.tsx):
/// fetch /api/config (maintenance / forced-update blockers), then restore
/// the session from the stored token or the locally cached profile.
class BootScreen extends StatefulWidget {
  final ApiClient api;
  const BootScreen({super.key, required this.api});

  @override
  State<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<BootScreen> {
  VideoPlayerController? _video;
  bool _videoReady = false;
  String? _blocker; // 'maintenance' | 'update' | 'network'
  AppConfig? _cfg;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
    _start();
  }

  void _initVideo() {
    // Start the video only after the first frame (logo + static image)
    // is on screen, so a video-layer problem can never blank the launch.
    const disableVideo = bool.fromEnvironment('DISABLE_VIDEO');
    if (disableVideo) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void>.delayed(const Duration(milliseconds: 400), () {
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
    _video?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    final api = widget.api;

    AppConfig cfg;
    try {
      cfg = await api.fetchConfig();
    } catch (_) {
      if (!mounted) return;
      _enterOfflineOrOnboarding();
      return;
    }
    if (!mounted) return;
    setState(() => _cfg = cfg);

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
        final result = await api.fetchMe();
        if (!mounted) return;
        _goHome(result.me, result.unread, online: true, cfg: cfg);
        return;
      } on ApiException catch (e) {
        if (e.status == 401) {
          await api.setToken(null);
          if (!mounted) return;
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

  void _enterOfflineOrOnboarding({AppConfig? cfg}) {
    final cached = widget.api.readCachedMe();
    final effectiveCfg = cfg ?? _cfg;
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
    final video = _video;
    return Scaffold(
      backgroundColor: GameColors.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/art/bg-coffeehouse.jpg',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                const ColoredBox(color: GameColors.bg),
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
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x59000000),
                  Color(0x00000000),
                  Color(0xBF120A06),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: _blocker == null
                  ? _buildLoading()
                  : _buildBlocker(_blocker!),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoading() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/art/logo.webp',
          width: 280,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
        const SizedBox(height: 28),
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: GameColors.gold,
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'در حال بارگذاری…',
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<String>(
          valueListenable: ErrorStore.notifier,
          builder: (_, message, ___) => message.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildBlocker(String kind) {
    final String title;
    final String body;
    switch (kind) {
      case 'maintenance':
        title = 'در حال تعمیر';
        body = 'سرور بازی موقتاً در حال تعمیر است؛ کمی بعد دوباره تلاش کنید.';
        break;
      case 'update':
        title = 'نسخه جدید موجود است';
        body = 'برای ادامه بازی، نسخه جدید حکم‌سرا را از فروشگاه دریافت کنید.';
        break;
      default:
        title = 'اتصال برقرار نشد';
        body = 'اتصال اینترنت را بررسی کنید و دوباره تلاش کنید.';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/art/logo.webp',
            width: 200,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
          const SizedBox(height: 24),
          Text(
            title,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: GameColors.gold,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, height: 1.7),
          ),
          const SizedBox(height: 24),
          ValueListenableBuilder<String>(
            valueListenable: ErrorStore.notifier,
            builder: (_, message, ___) => message.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 11),
                    ),
                  ),
          ),
          if (kind == 'network')
            FilledButton(
              onPressed: () {
                setState(() => _blocker = null);
                _start();
              },
              style: FilledButton.styleFrom(
                backgroundColor: GameColors.gold,
                foregroundColor: const Color(0xFF2A1D00),
              ),
              child: const Text('تلاش دوباره'),
            ),
        ],
      ),
    );
  }
}
