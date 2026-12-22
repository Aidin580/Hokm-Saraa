import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'ui_kit.dart';

/// Rewarded ad flow (web RewardedAd): POST /api/ads {placement,action:start}
/// → if mode != sandbox, toast `adUnavailable`; sandbox shows a full-screen
/// overlay counting down `minSeconds+1`, then completes → coin sfx + toast.
Future<bool> showRewardedAd(
  BuildContext context,
  ApiClient api, {
  String placement = 'home',
  AppConfig? cfg,
}) async {
  Map<String, dynamic> session;
  try {
    session = await api.adStart(placement);
  } on ApiException catch (e) {
    GameAudio.error();
    toastErr(errorFa(e.code));
    return false;
  } catch (_) {
    toastErr(errorFa('network'));
    return false;
  }
  final mode = '${session['mode'] ?? 'sandbox'}';
  if (mode != 'sandbox') {
    GameAudio.error();
    toastAd('تبلیغ در دسترس نیست');
    return false;
  }
  final nonce = '${session['nonce'] ?? ''}';
  final minSeconds = (session['minSeconds'] as num?)?.toInt() ??
      cfg?.adMinSeconds ??
      5;
  final reward = (session['reward'] as num?)?.toInt() ?? cfg?.adReward ?? 150;
  if (!context.mounted) return false;

  var credited = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: const Color(0xE6000000), // black/90
    builder: (ctx) => _AdOverlay(
      seconds: minSeconds + 1, // web counts minSeconds+1 total
      reward: reward,
      onComplete: () async {
        try {
          await api.adComplete(nonce);
          credited = true;
        } catch (_) {}
      },
    ),
  );
  return credited;
}

/// Compact variant used on Home (web RewardedAd compact): ghost pill.
class RewardedAdButton extends StatelessWidget {
  final ApiClient api;
  final String placement;
  final AppConfig? cfg;
  final VoidCallback? onRewarded;
  final bool compact;

  const RewardedAdButton({
    super.key,
    required this.api,
    required this.placement,
    this.cfg,
    this.onRewarded,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final run = () async {
      final ok = await showRewardedAd(context, api, placement: placement, cfg: cfg);
      if (ok) onRewarded?.call();
    };
    if (compact) {
      return CircleIconButton(
        onPressed: run,
        child: const Text('🎬', style: TextStyle(fontSize: 20, height: 1)),
      );
    }
    return GameButton.gold(
      onPressed: run,
      expand: true,
      child: const Text('🎬 تماشای تبلیغ و گرفتن جایزه'),
    );
  }
}

/// Low-coins panel button variant (web: btn-gold full width).
class RewardedAdGoldButton extends StatelessWidget {
  final ApiClient api;
  final String placement;
  final AppConfig? cfg;
  final VoidCallback? onRewarded;

  const RewardedAdGoldButton({
    super.key,
    required this.api,
    required this.placement,
    this.cfg,
    this.onRewarded,
  });

  @override
  Widget build(BuildContext context) {
    return GameButton.gold(
      expand: true,
      onPressed: () async {
        final ok = await showRewardedAd(context, api, placement: placement, cfg: cfg);
        if (ok) onRewarded?.call();
      },
      child: const Text('🎬 تماشای تبلیغ و گرفتن جایزه'),
    );
  }
}

class _AdOverlay extends StatefulWidget {
  final int seconds;
  final int reward;
  final Future<void> Function() onComplete;

  const _AdOverlay({
    required this.seconds,
    required this.reward,
    required this.onComplete,
  });

  @override
  State<_AdOverlay> createState() => _AdOverlayState();
}

class _AdOverlayState extends State<_AdOverlay> {
  int _left = 0;
  bool _done = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _left = widget.seconds;
    GameAudio.coin();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      if (_left > 1) {
        setState(() => _left--);
      } else {
        _timer?.cancel();
        setState(() {
          _left = 0;
          _done = true;
        });
        await widget.onComplete();
        if (!mounted) return;
        GameAudio.coin();
        toastOk('+${faNum(widget.reward)} سکه!');
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xE6000000)),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📺', style: TextStyle(fontSize: 56)),
              const SizedBox(height: 12),
              Text('جایزه بعد از ${faNum(widget.seconds)} ثانیه…',
                  style: const TextStyle(fontSize: 14, color: Colors.white70)),
              const SizedBox(height: 8),
              Text(faNum(_left),
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: GameColors.gold)),
            ],
          ),
        ),
      ],
    );
  }
}
