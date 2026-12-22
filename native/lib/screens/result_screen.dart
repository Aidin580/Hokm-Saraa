import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';

/// One player's line in the result panel (web MatchResult.players).
class ResultPlayer {
  final int seat;
  final String name;
  final String avatar;
  final String frame;
  final bool bot;
  final bool won;
  final int coins;
  final int xp;
  final int levelBefore;
  final int levelAfter;
  final bool left;

  const ResultPlayer({
    required this.seat,
    required this.name,
    required this.avatar,
    required this.frame,
    this.bot = false,
    required this.won,
    this.coins = 0,
    this.xp = 0,
    this.levelBefore = 1,
    this.levelAfter = 1,
    this.left = false,
  });

  static ResultPlayer fromJson(Map<String, dynamic> j) {
    return ResultPlayer(
      seat: (j['seat'] as num?)?.toInt() ?? 0,
      name: '${j['name'] ?? ''}',
      avatar: '${j['avatar'] ?? 'av_cyrus'}',
      frame: '${j['frame'] ?? 'fr_basic'}',
      bot: j['bot'] == true,
      won: j['won'] == true,
      coins: (j['coins'] as num?)?.toInt() ?? 0,
      xp: (j['xp'] as num?)?.toInt() ?? 0,
      levelBefore: (j['levelBefore'] as num?)?.toInt() ?? 1,
      levelAfter: (j['levelAfter'] as num?)?.toInt() ?? 1,
      left: j['left'] == true,
    );
  }
}

class MatchResultData {
  final int winnerTeam;
  final List<int> handsWon; // [team0, team1]
  final List<ResultPlayer> players;

  const MatchResultData({
    required this.winnerTeam,
    required this.handsWon,
    required this.players,
  });

  static MatchResultData? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = Map<String, dynamic>.from(j);
    final hw = (m['handsWon'] as List?) ?? const [];
    final players = (m['players'] as List?) ?? const [];
    return MatchResultData(
      winnerTeam: (m['winnerTeam'] as num?)?.toInt() ?? 0,
      handsWon: [
        (hw.isNotEmpty ? hw[0] as num? : 0)?.toInt() ?? 0,
        (hw.length > 1 ? hw[1] as num? : 0)?.toInt() ?? 0,
      ],
      players: players
          .whereType<Map>()
          .map((p) => ResultPlayer.fromJson(Map<String, dynamic>.from(p)))
          .toList(),
    );
  }
}

/// Result screen (web ResultScreen): trophy, confetti on win, score
/// panel, player rows, practice note offline, rewarded ad + home btn.
class ResultScreen extends StatefulWidget {
  final MatchResultData result;
  final bool offline;
  final int you;
  final ApiClient? api;
  final AppConfig? cfg;
  final VoidCallback onBackHome;
  final VoidCallback? onRewarded;

  const ResultScreen({
    super.key,
    required this.result,
    required this.offline,
    required this.you,
    required this.onBackHome,
    this.api,
    this.cfg,
    this.onRewarded,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen>
    with TickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2500))
    ..repeat(reverse: true);
  late final AnimationController _confetti = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 9000))
    ..repeat();

  bool get _won => widget.result.winnerTeam == widget.you % 2;

  @override
  void initState() {
    super.initState();
    if (_won) {
      GameAudio.win();
    } else {
      GameAudio.lose();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final myTeam = widget.you % 2;
    final mine = r.players.where((p) => p.seat == widget.you).toList();
    final order = [...r.players]
      ..sort((a, b) {
        final w = (b.won ? 1 : 0) - (a.won ? 1 : 0);
        return w != 0 ? w : a.seat - b.seat;
      });
    final screenH = MediaQuery.of(context).size.height;

    return BodyGradient(
      child: FadeIn(
        child: Stack(
          children: [
            if (_won)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _confetti,
                    builder: (_, __) {
                      final elapsed = _confetti.value * 9000;
                      return Stack(
                        children: [
                          for (var i = 0; i < 26; i++)
                            _piece(i, elapsed, screenH),
                        ],
                      );
                    },
                  ),
                ),
              ),
            SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 512),
                  child: Column(
                    children: [
                      const SizedBox(height: 24),
                      AnimatedBuilder(
                        animation: _float,
                        builder: (_, child) => Transform.translate(
                          offset: Offset(0, -6 * Curves.easeInOut.transform(_float.value)),
                          child: child,
                        ),
                        child: Text(_won ? '🏆' : '🎴',
                            style: const TextStyle(fontSize: 60)),
                      ),
                      const SizedBox(height: 8),
                      Text(_won ? 'پیروزی!' : 'شکست',
                          style: TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w900,
                              color: _won
                                  ? GameColors.gold
                                  : const Color(0xCCFFFFFF))),
                      const SizedBox(height: 20),
                      SlideUpIn(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: panelDecoration(),
                          child: Column(
                            children: [
                              const Text('نتیجه نهایی',
                                  style: TextStyle(
                                      fontSize: 12, color: Color(0x99FFFFFF))),
                              const SizedBox(height: 12),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Column(
                                      children: [
                                        const Text('ما',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: Color(0x99FFFFFF))),
                                        Text(faNum(r.handsWon[myTeam]),
                                            style: const TextStyle(
                                                fontSize: 48,
                                                fontWeight: FontWeight.w900,
                                                color: GameColors.gold,
                                                height: 1.1)),
                                      ],
                                    ),
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(horizontal: 24),
                                      child: Text('–',
                                          style: TextStyle(
                                              fontSize: 24,
                                              color: Color(0x66FFFFFF))),
                                    ),
                                    Column(
                                      children: [
                                        const Text('آن‌ها',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: Color(0x99FFFFFF))),
                                        Text(faNum(r.handsWon[1 - myTeam]),
                                            style: const TextStyle(
                                                fontSize: 48,
                                                fontWeight: FontWeight.w900,
                                                height: 1.1)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              for (final p in order) ...[
                                _playerRow(p),
                                if (p != order.last) const SizedBox(height: 8),
                              ],
                              if (widget.offline) ...[
                                const SizedBox(height: 12),
                                const Text(
                                    'بازی تمرینی — سکه یا امتیاز تجربه داده نمی‌شود.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 12, color: Color(0x8CFFFFFF))),
                              ],
                              if (!widget.offline &&
                                  mine.isNotEmpty &&
                                  mine.first.levelAfter >
                                      mine.first.levelBefore) ...[
                                const SizedBox(height: 12),
                                PopIn(
                                  child: Text(
                                      'ارتقای سطح! ${faNum(mine.first.levelAfter)}',
                                      style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF7BE0A8))),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (widget.api != null)
                        RewardedAdButton(
                          api: widget.api!,
                          placement: 'result',
                          cfg: widget.cfg,
                          onRewarded: widget.onRewarded,
                        ),
                      const SizedBox(height: 12),
                      GameButton.gold(
                        expand: true,
                        minHeight: 56,
                        fontSize: 18,
                        onPressed: () {
                          GameAudio.click();
                          widget.onBackHome();
                        },
                        child: const Text('بازگشت به خانه'),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _piece(int i, double elapsedMs, double screenH) {
    const colors = [
      Color(0xFFE8C767),
      Color(0xFF5FE39B),
      Color(0xFFFF6A6A),
      Color(0xFF7CC4FF),
    ];
    final dur = (3 + (i % 3)) * 1000.0;
    final delay = (i % 9) * 250.0;
    var t = (elapsedMs - delay) % dur;
    if (t < 0) t += dur;
    final p = t / dur;
    final leftPct = ((i * 37) % 100) / 100;
    final size = 6.0 + (i % 4) * 3;
    final y = -20 + p * (screenH + 40);
    return Positioned(
      left: leftPct * MediaQuery.of(context).size.width,
      top: y,
      child: Opacity(
        opacity: 1 - 0.1 * p,
        child: Transform.rotate(
          angle: p * 720 * math.pi / 180,
          child: Container(
            width: size,
            height: size * 1.6,
            decoration: BoxDecoration(
              color: colors[i % 4],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }

  Widget _playerRow(ResultPlayer p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.won
            ? GameColors.gold.withAlpha(38) // gold/15
            : const Color(0x40000000), // black/25
        borderRadius: BorderRadius.circular(16),
        border: p.won
            ? Border.all(color: GameColors.gold.withAlpha(128))
            : null,
      ),
      child: Row(
        children: [
          AvatarWidget(avatar: p.avatar, frame: p.frame, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.bold)),
                    ),
                    if (p.bot) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 0),
                        decoration: BoxDecoration(
                          color: GameColors.aiBg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text('AI',
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: GameColors.aiGreen)),
                      ),
                    ],
                    if (p.seat == widget.you) ...[
                      const SizedBox(width: 4),
                      const Text('(شما)',
                          style: TextStyle(
                              fontSize: 12, color: GameColors.gold)),
                    ],
                  ],
                ),
                Text(
                  'سطح ${faNum(p.levelAfter)}'
                  '${p.levelAfter > p.levelBefore ? '  ⬆ ارتقای سطح!' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    color: p.levelAfter > p.levelBefore
                        ? const Color(0xFF7BE0A8)
                        : const Color(0x8CFFFFFF),
                    fontWeight: p.levelAfter > p.levelBefore
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
          if (!widget.offline && !p.bot)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (p.won && !p.left) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('+${faNum(p.coins)}',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: GameColors.gold)),
                      const SizedBox(width: 4),
                      const Coin(size: 14),
                    ],
                  ),
                  Text('+${faNum(p.xp)} امتیاز تجربه',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF7BE0A8))),
                ] else
                  const Text('—',
                      style: TextStyle(
                          fontSize: 12, color: Color(0x66FFFFFF))),
              ],
            ),
          if (p.won)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 8),
              child: Text('👑', style: TextStyle(fontSize: 18)),
            ),
        ],
      ),
    );
  }
}
