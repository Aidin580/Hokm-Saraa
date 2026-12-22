import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/screen_scaffold.dart';
import 'lobby_screen.dart';
import 'online_match_screen.dart';

/// Online table selection (web OnlineSetup): per-length fee/prize
/// cards with quick-match and private-lobby creation.
class OnlineSetupScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final ValueChanged<Me> onMeChanged;

  const OnlineSetupScreen({
    super.key,
    required this.api,
    required this.me,
    required this.onMeChanged,
    this.cfg,
  });

  @override
  State<OnlineSetupScreen> createState() => _OnlineSetupScreenState();
}

class _OnlineSetupScreenState extends State<OnlineSetupScreen> {
  int _len = 3;
  bool _busy = false;

  int _fee(int l) => widget.cfg?.entryFee['$l'] ?? const {3: 100, 5: 200, 7: 300}[l]!;

  Future<void> _refreshMe() async {
    try {
      final r = await widget.api.fetchMe();
      widget.onMeChanged(r.me);
    } catch (_) {}
  }

  void _goMatch(int matchId) {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => OnlineMatchScreen(api: widget.api, matchId: matchId),
    ));
  }

  void _goLobby() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LobbyScreen(api: widget.api, onMeChanged: widget.onMeChanged),
    ));
  }

  Future<void> _join(String action, int length) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.api.lobbyAction({'action': action, 'length': length});
      await _refreshMe();
      if (!mounted) return;
      final matchId = (r['matchId'] as num?)?.toInt();
      if (matchId != null) {
        _goMatch(matchId);
      } else {
        _goLobby();
      }
    } on ApiException catch (e) {
      GameAudio.error();
      if (!mounted) return;
      if (e.code == 'in_lobby') {
        _goLobby();
      } else if (e.code == 'in_match' && e.data['matchId'] is num) {
        _goMatch((e.data['matchId'] as num).toInt());
      } else {
        showGameToast(context, errorFa(e.code));
      }
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _watchAd() async {
    final ok = await showRewardedAd(context, widget.api,
        placement: 'lowcoins', cfg: widget.cfg);
    if (ok) {
      GameAudio.coin();
      await _refreshMe();
      if (mounted) showGameToast(context, 'جایزه دریافت شد');
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final restricted = me.isRestricted;
    final minFee = [3, 5, 7].map(_fee).reduce((a, b) => a < b ? a : b);
    return GameScreenScaffold(
      title: 'میزهای آنلاین',
      right: CoinsChip(coins: me.coins),
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (restricted)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF5B1D1D),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '⛔ دسترسی آنلاین شما محدود شده است${me.onlineBanUntil != null ? ' تا ${me.onlineBanUntil!.split('T').first}' : ''}',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          for (final l in [3, 5, 7]) ...[
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                GameAudio.click();
                setState(() => _len = l);
              },
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: GameColors.panel,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: _len == l ? GameColors.gold : GameColors.line,
                      width: _len == l ? 2 : 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${faNum(l)} دست',
                                style: const TextStyle(
                                    fontSize: 19, fontWeight: FontWeight.bold)),
                            Text('برد با ${(l + 1) ~/ 2} دست',
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.white54)),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('ورودی: ${faNum(_fee(l))} 🪙',
                                style: const TextStyle(fontSize: 13)),
                            Text('جایزه: ${faNum(_fee(l) * 2)} 🪙',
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
                          child: FilledButton(
                            onPressed: _busy ||
                                    restricted ||
                                    me.coins < _fee(l)
                                ? null
                                : () => _join('quick', l),
                            style: FilledButton.styleFrom(
                                backgroundColor: GameColors.gold,
                                foregroundColor: const Color(0xFF2A1D00)),
                            child: Text(me.coins < _fee(l)
                                ? 'سکه کافی نیست'
                                : '⚡ بازی سریع'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy ||
                                    restricted ||
                                    me.coins < _fee(l)
                                ? null
                                : () => _join('create', l),
                            child: const Text('👥 ساخت لابی خصوصی'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (me.coins < minFee)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0x40000000),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: GameColors.line),
              ),
              child: Column(
                children: [
                  Text(
                      'سکه‌ات کم شده؛ با دیدن تبلیغ ${faNum(widget.cfg?.adReward ?? 150)} سکه بگیر.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Colors.white70)),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _watchAd,
                    style: FilledButton.styleFrom(
                        backgroundColor: GameColors.gold,
                        foregroundColor: const Color(0xFF2A1D00)),
                    child: const Text('تماشای تبلیغ و دریافت سکه'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'صندلی‌های خالی با بازیکن‌های واقعی پر می‌شوند و در صورت نبودشان، بعد از کمی انتظار هوش مصنوعی جای آن‌ها را می‌گیرد.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.white38),
          ),
        ],
      ),
    );
  }
}
