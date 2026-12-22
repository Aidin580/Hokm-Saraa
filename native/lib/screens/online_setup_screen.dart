import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/game_background.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';

/// Online tables (web OnlineSetup): three length cards with entry fee /
/// prize, quick-match and create-lobby actions, low-coins ad panel.
class OnlineSetupScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final void Function(Me me) onMeChanged;
  final void Function(int matchId) onJoinMatch;
  final VoidCallback onOpenLobby;

  const OnlineSetupScreen({
    super.key,
    required this.api,
    required this.me,
    required this.cfg,
    required this.onMeChanged,
    required this.onJoinMatch,
    required this.onOpenLobby,
  });

  @override
  State<OnlineSetupScreen> createState() => _OnlineSetupScreenState();
}

class _OnlineSetupScreenState extends State<OnlineSetupScreen> {
  int _len = 3;
  bool _busy = false;
  late Me _me;

  @override
  void initState() {
    super.initState();
    _me = widget.me;
  }

  bool get _restricted =>
      (_me.onlineBanUntil?.isNotEmpty ?? false) ||
      (_me.restrictedUntil?.isNotEmpty ?? false);

  Future<void> _join(String action, int length) async {
    setState(() => _busy = true);
    try {
      final r = await widget.api
          .lobbyAction({'action': action, 'length': length});
      try {
        final result = await widget.api.fetchMe();
        if (mounted) setState(() => _me = result.me);
        widget.onMeChanged(result.me);
      } catch (_) {}
      if (!mounted) return;
      final matchId = (r['matchId'] as num?)?.toInt();
      if (matchId != null) {
        widget.onJoinMatch(matchId);
      } else {
        widget.onOpenLobby();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'in_lobby') {
        widget.onOpenLobby();
      } else if (e.code == 'in_match') {
        final mid = (e.data['matchId'] as num?)?.toInt();
        if (mid != null) widget.onJoinMatch(mid);
      } else {
        GameAudio.error();
        toastErr(errorFa(e.code));
      }
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.cfg!;
    final fees = cfg.entryFee;
    final minFee = fees.values.isEmpty
        ? 100
        : fees.values.reduce((a, b) => a < b ? a : b);

    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: 'میزهای آنلاین',
          onBack: () => Navigator.of(context).pop(),
          right: CoinsChip(coins: _me.coins),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_restricted) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5B1D1D),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '⛔ بازی آنلاین تا ${_restrictedDate()} محدود است',
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
              for (final l in [3, 5, 7]) ...[
                _lengthCard(l, fees['$l'] ?? 100),
                const SizedBox(height: 12),
              ],
              if (_me.coins < minFee) ...[
                const SizedBox(height: 4),
                PopIn(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x40000000),
                      borderRadius: BorderRadius.circular(16),
                      border:
                          Border.all(color: GameColors.gold.withAlpha(102)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'سکه‌ی کافی برای بازی نداری. با دیدن یک تبلیغ کوتاه ${faNum(cfg?.adReward ?? 150)} سکه بگیر.',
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
                          cfg: cfg,
                          onRewarded: () async {
                            try {
                              final result = await widget.api.fetchMe();
                              if (mounted) setState(() => _me = result.me);
                              widget.onMeChanged(result.me);
                            } catch (_) {}
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text('صندلی‌های خالی توسط مچ‌میکینگ پر می‌شود',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0x80FFFFFF))),
            ],
          ),
        ),
      ),
    );
  }

  String _restrictedDate() {
    final raw = _me.onlineBanUntil ?? _me.restrictedUntil ?? '';
    final d = parseServerDate(raw);
    return d == null ? '' : faDateTime(d);
  }

  Widget _lengthCard(int l, int fee) {
    final selected = _len == l;
    final can = _me.coins >= fee && !_restricted;
    return SlideUpIn(
      child: GestureDetector(
        onTap: () => setState(() => _len = l),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: panelDecoration(highlighted: selected),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${faNum(l)} دست',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 2),
                      Text('اولین به ${faNum(((l + 1) / 2).ceil())}',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0x99FFFFFF))),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('ورودی: ',
                              style: TextStyle(fontSize: 14)),
                          Text(faNum(fee),
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: GameColors.gold)),
                          const SizedBox(width: 4),
                          const Coin(),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text('هر برنده ${faNum(fee * 2)} سکه می‌گیرد',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF7BE0A8))),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GameButton.gold(
                      fontSize: 14,
                      onPressed: (can && !_busy) ? () => _join('quick', l) : null,
                      child: Text(can ? '⚡ بازی سریع' : 'سکه کافی نیست'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GameButton.ghost(
                      fontSize: 14,
                      onPressed: (can && !_busy) ? () => _join('create', l) : null,
                      child: const Text('👥 بازی با دوستان'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
