import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'screen_scaffold.dart';

/// Rewarded ad flow (web RewardedAd): start a server session, show a
/// countdown for the server's minimum watch time, then complete it;
/// the server credits the coins (sandbox mode). Returns true when a
/// reward was credited.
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
    if (context.mounted) showGameToast(context, errorFa(e.code));
    return false;
  } catch (_) {
    if (context.mounted) showGameToast(context, errorFa('network'));
    return false;
  }
  final mode = '${session['mode'] ?? cfg?.adMode ?? 'sandbox'}';
  if (mode != 'sandbox') {
    if (context.mounted) {
      showGameToast(context, errorFa('server_verification_required'));
    }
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
    builder: (ctx) => _AdDialog(
      seconds: minSeconds,
      reward: reward,
      onComplete: () async {
        try {
          await api.adComplete(nonce);
          credited = true;
        } on ApiException catch (e) {
          if (ctx.mounted) showGameToast(ctx, errorFa(e.code));
        } catch (_) {
          if (ctx.mounted) showGameToast(ctx, errorFa('network'));
        }
      },
    ),
  );
  return credited;
}

class _AdDialog extends StatefulWidget {
  final int seconds;
  final int reward;
  final Future<void> Function() onComplete;

  const _AdDialog({
    required this.seconds,
    required this.reward,
    required this.onComplete,
  });

  @override
  State<_AdDialog> createState() => _AdDialogState();
}

class _AdDialogState extends State<_AdDialog> {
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
        if (mounted) Navigator.of(context).pop();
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
    final total = widget.seconds <= 0 ? 1 : widget.seconds;
    return AlertDialog(
      backgroundColor: GameColors.panel,
      title: const Text('تبلیغ جایزه‌دار',
          style: TextStyle(color: GameColors.gold, fontSize: 17)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('لطفاً تا پایان تبلیغ صبر کنید…',
              style: TextStyle(fontSize: 13, color: Colors.white70)),
          const SizedBox(height: 14),
          Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 84,
                height: 84,
                child: CircularProgressIndicator(
                  value: _done ? 1 : (_left / total),
                  strokeWidth: 7,
                  color: GameColors.gold,
                  backgroundColor: const Color(0x40000000),
                ),
              ),
              Text(_done ? '✓' : faNum(_left),
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: GameColors.gold)),
            ],
          ),
          const SizedBox(height: 12),
          Text('جایزه بعد از تبلیغ: ${faNum(widget.reward)} 🪙',
              style: const TextStyle(fontSize: 13, color: Colors.white70)),
        ],
      ),
    );
  }
}
