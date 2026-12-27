import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/game_background.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

/// Online tables (web OnlineSetup): three length cards with entry fee /
/// prize, quick-match and create-lobby actions, low-coins ad panel.
class OnlineSetupScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final void Function(Me me) onMeChanged;
  final void Function(int matchId) onJoinMatch;
  final VoidCallback onOpenLobby;

  OnlineSetupScreen({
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
    LangScope.of(context);
    final cfg = widget.cfg!;
    final fees = cfg.entryFee;
    final minFee = fees.values.isEmpty
        ? 100
        : fees.values.reduce((a, b) => a < b ? a : b);

    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('onlineTables'),
          onBack: () => safePop(context),
          right: CoinsChip(coins: _me.coins),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_restricted) ...[
                Container(
                  margin: EdgeInsets.only(bottom: 12),
                  padding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Color(0xFF5B1D1D),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    sf('n_online_restricted', [_restrictedDate()]),
                    style: TextStyle(
                        fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                            .clamp(12.0, 14.0)),
                  ),
                ),
              ],
              for (final l in [3, 5, 7]) ...[
                _lengthCard(l, fees['$l'] ?? 100),
                SizedBox(height: 12),
              ],
              if (_me.coins < minFee) ...[
                SizedBox(height: 4),
                PopIn(
                  child: Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Color(0x40000000),
                      borderRadius: BorderRadius.circular(16),
                      border:
                          Border.all(color: GameColors.gold.withAlpha(102)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          sf('low_coins_ad', [faNum(cfg?.adReward ?? 150)]),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: (MediaQuery.sizeOf(context).width * 0.031)
                                  .clamp(10.5, 12.0),
                              color: Color(0xBFFFFFFF),
                              height: 1.7),
                        ),
                        SizedBox(height: 8),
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
              SizedBox(height: 16),
              Text(s('fillAI'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(context).width * 0.031)
                          .clamp(10.5, 12.0),
                      color: Color(0x80FFFFFF))),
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
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final handsF = (sheetW * 0.051).clamp(16.0, 20.0);
    final feeF = (sheetW * 0.036).clamp(12.0, 14.0);
    final winF = (sheetW * 0.031).clamp(10.5, 12.0);
    final btnF = (sheetW * 0.036).clamp(12.0, 14.0);
    final selected = _len == l;
    final can = _me.coins >= fee && !_restricted;
    return SlideUpIn(
      child: GestureDetector(
        onTap: () => setState(() => _len = l),
        child: Container(
          padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.041)
                .clamp(11.0, 16.0)),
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
                      Text(sf('hands_n', [faNum(l)]),
                          style: TextStyle(
                              fontSize: handsF, fontWeight: FontWeight.w900)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s('entry_prefix'),
                              style: TextStyle(fontSize: feeF)),
                          Text(faNum(fee),
                              style: TextStyle(
                                  fontSize: feeF,
                                  fontWeight: FontWeight.bold,
                                  color: GameColors.gold)),
                          SizedBox(width: 4),
                          Coin(),
                        ],
                      ),
                      SizedBox(height: 2),
                      Text(sf('each_winner', [faNum(fee * 2)]),
                          style: TextStyle(
                              fontSize: winF, color: Color(0xFF7BE0A8))),
                    ],
                  ),
                ],
              ),
              SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GameButton.gold(
                      fontSize: btnF,
                      onPressed: (can && !_busy) ? () => _join('quick', l) : null,
                      child: Text(can ? s('quick_game') : s('err_insufficient_coins')),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: GameButton.ghost(
                      fontSize: btnF,
                      onPressed: (can && !_busy) ? () => _join('create', l) : null,
                      child: Text(s('play_friends')),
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
