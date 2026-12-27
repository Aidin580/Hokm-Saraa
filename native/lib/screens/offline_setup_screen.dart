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
import '../core/strings.dart';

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

  OfflineSetupScreen({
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
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final smallF = (sheetW * 0.031).clamp(10.5, 12.0);
    final startF = (sheetW * 0.046).clamp(15.0, 18.0);
    final startH = (sheetW * 0.143).clamp(46.0, 56.0);
    final enough = _balance >= _fee;
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('offlineMode'),
          onBack: () => safePop(context),
          right: CoinsChip(coins: _balance),
          child: SlideUpIn(
            child: Container(
              padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
              decoration: panelDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    sf('offline_practice_desc', [faNum(_fee)]),
                    style: TextStyle(
                        fontSize: bodyF, color: Color(0xB3FFFFFF), height: 1.7),
                  ),
                  SizedBox(height: 20),
                  Text(s('matchLength'),
                      style: TextStyle(
                          fontSize: bodyF, fontWeight: FontWeight.bold)),
                  SizedBox(height: 8),
                  Segmented<int>(
                    value: _len,
                    options: [
                      (3, sf('hands_n', [faNum(3)])),
                      (5, sf('hands_n', [faNum(5)])),
                      (7, sf('hands_n', [faNum(7)])),
                    ],
                    onChange: (v) => setState(() => _len = v),
                  ),
                  SizedBox(height: 20),
                  Text(s('difficulty'),
                      style: TextStyle(
                          fontSize: bodyF, fontWeight: FontWeight.bold)),
                  SizedBox(height: 8),
                  Segmented<AiLevel>(
                    value: _level,
                    options: [
                      (AiLevel.easy, s('easy')),
                      (AiLevel.medium, s('medium')),
                      (AiLevel.hard, s('hard')),
                    ],
                    onChange: (v) => setState(() => _level = v),
                  ),
                  if (_pending > 0) ...[
                    SizedBox(height: 12),
                    Text(sf('offline_pending', [faNum(_pending)]),
                        style: TextStyle(
                            fontSize: smallF, color: Color(0x80FFFFFF))),
                  ],
                  SizedBox(height: 20),
                  GameButton.green(
                    expand: true,
                    minHeight: startH,
                    fontSize: startF,
                    onPressed: (enough && !_busy) ? _start : null,
                    child: enough
                        ? Text(sf('start_cost', [faNum(_fee)]))
                        : Text(s('err_insufficient_coins')),
                  ),
                  if (!enough) ...[
                    SizedBox(height: 16),
                    PopIn(
                      child: Container(
                        padding: EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Color(0x40000000),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: GameColors.gold.withAlpha(102)),
                        ),
                        child: Column(
                          children: [
                            Text(
                              sf('low_coins_ad', [faNum(widget.cfg?.adReward ?? 150)]),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: smallF,
                                  color: Color(0xBFFFFFFF),
                                  height: 1.7),
                            ),
                            SizedBox(height: 8),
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
