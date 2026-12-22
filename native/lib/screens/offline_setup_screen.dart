import 'dart:async';

import 'dart:math';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../game/hokm_ai.dart';
import '../widgets/game_background.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';

/// Offline setup (web OfflineSetup): length + difficulty segmented
/// controls, entry fee charged up front (queued locally when the
/// server is unreachable), low-coins ad panel.
class OfflineSetupScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final bool online;
  final void Function(int coins) onCoinsChanged;
  final void Function(Me me, int length, AiLevel level) onStartMatch;

  const OfflineSetupScreen({
    super.key,
    required this.api,
    required this.me,
    required this.cfg,
    required this.online,
    required this.onCoinsChanged,
    required this.onStartMatch,
  });

  @override
  State<OfflineSetupScreen> createState() => _OfflineSetupScreenState();
}

class _OfflineSetupScreenState extends State<OfflineSetupScreen> {
  int _len = 3;
  AiLevel _level = AiLevel.medium;
  bool _busy = false;
  int? _coinsOverride;

  int get _effCoins => _coinsOverride ?? widget.me.coins;

  int get _fee => widget.cfg?.offlineFee ?? 75;
  int get _pending =>
      widget.api.prefs.getStringList('hs_pending_offline')?.length ?? 0;
  int get _balance =>
      _effCoins - (widget.online ? 0 : _pending * _fee);

  String _newId() {
    final raw =
        '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(1 << 30)}';
    return raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '').padRight(10, 'x');
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    final id = _newId();
    Me me = widget.me;
    try {
      final r = await widget.api.startOfflineFee(id);
      final balance = (r['balance'] as num?)?.toInt();
      if (balance != null) {
        me = me.copyWith(coins: balance);
        if (mounted) setState(() => _coinsOverride = balance);
        widget.onCoinsChanged(balance);
      }
    } on ApiException catch (e) {
      if (e.status == 0) {
        if (_balance < _fee) {
          if (mounted) {
            toastErr(errorFa('insufficient_coins'));
            setState(() => _busy = false);
          }
          return;
        }
        final prefs = widget.api.prefs;
        final list = prefs.getStringList('hs_pending_offline') ?? [];
        await prefs.setStringList('hs_pending_offline', [...list, id]);
        final newCoins = (_effCoins - _fee).clamp(0, 1 << 62);
        me = widget.me.copyWith(coins: newCoins);
        widget.onCoinsChanged(newCoins);
        if (mounted) setState(() => _coinsOverride = newCoins);
      } else {
        if (mounted) {
          toastErr(errorFa(e.code));
          setState(() => _busy = false);
        }
        return;
      }
    } catch (_) {
      if (mounted) {
        toastErr(errorFa('network'));
        setState(() => _busy = false);
      }
      return;
    }
    if (!mounted) return;
    GameAudio.coin();
    widget.onStartMatch(me, _len, _level);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final enough = _balance >= _fee;
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: 'حالت آفلاین',
          onBack: () => Navigator.of(context).pop(),
          right: CoinsChip(coins: _balance),
          child: SlideUpIn(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: panelDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'تمرین در برابر ۳ بازیکن هوش مصنوعی. هزینه: ${faNum(_fee)} سکه. بدون سکه و امتیاز جایزه.',
                    style: const TextStyle(
                        fontSize: 14, color: Color(0xB3FFFFFF), height: 1.7),
                  ),
                  const SizedBox(height: 20),
                  const Text('طول بازی',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Segmented<int>(
                    value: _len,
                    options: [
                      (3, '${faNum(3)} دست'),
                      (5, '${faNum(5)} دست'),
                      (7, '${faNum(7)} دست'),
                    ],
                    onChange: (v) => setState(() => _len = v),
                  ),
                  const SizedBox(height: 20),
                  const Text('سختی',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Segmented<AiLevel>(
                    value: _level,
                    options: const [
                      (AiLevel.easy, 'آسان'),
                      (AiLevel.medium, 'متوسط'),
                      (AiLevel.hard, 'سخت'),
                    ],
                    onChange: (v) => setState(() => _level = v),
                  ),
                  if (_pending > 0) ...[
                    const SizedBox(height: 12),
                    Text('هزینه‌های آفلاین پس از اتصال همگام می‌شود (${faNum(_pending)})',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0x80FFFFFF))),
                  ],
                  const SizedBox(height: 20),
                  GameButton.green(
                    expand: true,
                    minHeight: 56,
                    fontSize: 18,
                    onPressed: (enough && !_busy) ? _start : null,
                    child: enough
                        ? Text('شروع (${faNum(_fee)} سکه)')
                        : const Text('سکه کافی نیست'),
                  ),
                  if (!enough) ...[
                    const SizedBox(height: 16),
                    PopIn(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0x40000000),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: GameColors.gold.withAlpha(102)),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'سکه‌ی کافی برای بازی نداری. با دیدن یک تبلیغ کوتاه ${faNum(widget.cfg?.adReward ?? 150)} سکه بگیر.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xBFFFFFFF),
                                  height: 1.7),
                            ),
                            const SizedBox(height: 8),
                            RewardedAdGoldButton(
                              api: widget.api,
                              placement: 'lowcoins',
                              cfg: widget.cfg,
                              onRewarded: () async {
                                try {
                                  final fresh = await widget.api.fetchMe();
                                  if (!mounted) return;
                                  setState(() =>
                                      _coinsOverride = fresh.me.coins);
                                  widget.onCoinsChanged(fresh.me.coins);
                                } catch (_) {}
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
