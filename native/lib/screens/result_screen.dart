import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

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
  final int entryFee;
  final bool away;

  ResultPlayer({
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
    this.entryFee = 0,
    this.away = false,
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
      entryFee: (j['entryFee'] as num?)?.toInt() ?? 0,
      away: j['away'] == true,
    );
  }
}

class MatchResultData {
  final int winnerTeam;
  final List<int> handsWon; // [team0, team1]
  final List<ResultPlayer> players;

  MatchResultData({
    required this.winnerTeam,
    required this.handsWon,
    required this.players,
  });

  static MatchResultData? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = Map<String, dynamic>.from(j);
    final hw = (m['handsWon'] as List?) ?? [];
    final players = (m['players'] as List?) ?? [];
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

/// Match-end popup, overlaid on the match screen (formerly the
/// full-screen ResultScreen). A modal barrier dims the table and
/// swallows every tap — the finished table behind can never be
/// clicked — while the popup itself springs in with a glowing
/// medallion, sun rays, count-up score, staggered player rows and
/// (on a win) a canvas-drawn confetti rain. Confetti/rays are a
/// single CustomPainter repaint per frame instead of a stack of
/// animated widgets, and everything freezes under reduced motion.
class ResultPopup extends StatefulWidget {
  final MatchResultData result;
  final bool offline;
  final int you;
  final ApiClient? api;
  final AppConfig? cfg;
  final VoidCallback onBackHome;
  final VoidCallback? onRewarded;

  ResultPopup({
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
  State<ResultPopup> createState() => _ResultPopupState();
}

class _ResultPopupState extends State<ResultPopup>
    with TickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
      vsync: this, duration: Duration(milliseconds: 2500))
    ..repeat(reverse: true);
  late final AnimationController _spin = AnimationController(
      vsync: this, duration: Duration(milliseconds: 9000))
    ..repeat();

  bool _reduceMotion = false;
  bool _motionChecked = false;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_motionChecked) return;
    _motionChecked = true;
    _reduceMotion = MediaQuery.of(context).disableAnimations;
    if (_reduceMotion) {
      _float.stop();
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final screenH = MediaQuery.of(context).size.height;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Modal barrier: opaque and tap-swallowing, so nothing on
        // the finished table behind the popup can ever be clicked.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x73000000), Color(0xA6000000)],  // light enough for the table to tint through the glass
                ),
              ),
            ),
          ),
        ),
        // Full-screen confetti: WIN only (device report: colored
        // paper rained on the loss screen; this layer had missed
        // the _won gate the in-card confetti already had).
        if (_won)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _spin,
                  builder: (_, __) => CustomPaint(
                    painter: _ConfettiPainter(_spin.value),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: 512, maxHeight: screenH * 0.94),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: _reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 620),
                  builder: (_, t, child) {
                    final e =
                        const Cubic(0.2, 0.9, 0.25, 1.12).transform(t);
                    return Opacity(
                      opacity: t.clamp(0, 1),
                      child: Transform.translate(
                        offset: Offset(0, 26 * (1 - e)),
                        child: Transform.scale(
                            scale: 0.86 + 0.14 * e, child: child),
                      ),
                    );
                  },
                  // Shrink-to-fit (no scroll): the whole card scales
                  // down proportionally in short/small windows,
                  // same treatment as the home hero block.
                  child: LayoutBuilder(
                    builder: (context, constraints) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.center,
                      child: SizedBox(
                          width: constraints.maxWidth, child: _panel()),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _panel() {
    final r = widget.result;
    final myTeam = widget.you % 2;
    final myPts = r.handsWon[myTeam];
    final theirPts = r.handsWon[1 - myTeam];
    final diff = (myPts - theirPts).abs();
    final shutout = _won && theirPts == 0 && myPts > 0;
    // Continuous fonts tied to the window width (390px baseline).
    final rw2 = MediaQuery.sizeOf(context).width;
    final winF = (rw2 * 0.092).clamp(28.0, 36.0);
    final subF = (rw2 * 0.033).clamp(11.0, 13.0);
    final noteF = (rw2 * 0.031).clamp(10.5, 12.0);
    final lvlF = (rw2 * 0.036).clamp(12.0, 14.0);
    final btnH = (rw2 * 0.143).clamp(46.0, 56.0);
    final btnF = (rw2 * 0.046).clamp(15.0, 18.0);
    final mine = r.players.where((p) => p.seat == widget.you).toList();
    final order = [...r.players]
      ..sort((a, b) {
        final w = (b.won ? 1 : 0) - (a.won ? 1 : 0);
        return w != 0 ? w : a.seat - b.seat;
      });

    // Frosted-glass card: blur the dimmed table behind (the
    // BackdropFilter is clipped to the card, so the cost stays
    // local), then a warm translucent tint + bright rim keeps it
    // in the game's palette and readable. The shadow lives on
    // the outer wrapper — ClipRRect would clip an inner shadow.
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          const BoxShadow(
              color: Color(0x80000000),
              blurRadius: 32,
              offset: Offset(0, 18)),
          if (_won)
            BoxShadow(
                color: GameColors.gold.withAlpha(40),
                blurRadius: 42,
                offset: Offset.zero),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _won
                    ? const [
                        Color(0x40FFE1A8),
                        Color(0x14E8C767),
                        Color(0x08000000),
                      ]
                    : const [
                        Color(0x2EFFFFFF),
                        Color(0x14FFFFFF),
                        Color(0x08000000),
                      ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: _won
                    ? GameColors.gold.withAlpha(170)
                    : Colors.white.withAlpha(70),
                width: 1.5,
              ),
            ),
            child: Stack(
              children: [
                if (_won && !_reduceMotion)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _spin,
                          builder: (_, __) => CustomPaint(
                            painter: _ConfettiPainter(_spin.value),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                  ),
                Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _headerArt(),
          const SizedBox(height: 10),
          Text(_won ? s('victory') : s('defeat'),
              style: TextStyle(
                  fontSize: winF,
                  fontWeight: FontWeight.w900,
                  color: _won ? GameColors.gold : const Color(0xCCFFFFFF),
                  shadows: [
                    Shadow(
                        color: _won
                            ? GameColors.gold.withAlpha(90)
                            : Colors.transparent,
                        blurRadius: 18),
                  ])),
          const SizedBox(height: 4),
          Text(
              shutout
                  ? s('shutout_win')
                  : (_won ? s('win_subtitle') : s('lose_subtitle')),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: subF, color: const Color(0xB3FFFFFF))),
          const SizedBox(height: 16),
          _scorePanel(myPts, theirPts, diff),
          const SizedBox(height: 14),
          for (var i = 0; i < order.length; i++) ...[
            PopIn(
                delay: Duration(milliseconds: 220 + i * 80),
                child: _playerRow(order[i])),
            if (i < order.length - 1) const SizedBox(height: 8),
          ],
          if (widget.offline) ...[
            const SizedBox(height: 12),
            Text(s('practiceNote'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: noteF, color: const Color(0x8CFFFFFF))),
          ],
          if (!widget.offline &&
              mine.isNotEmpty &&
              mine.first.levelAfter > mine.first.levelBefore) ...[
            const SizedBox(height: 12),
            PopIn(
              delay: const Duration(milliseconds: 560),
              child: Text(sf('level_up', [faNum(mine.first.levelAfter)]),
                  style: TextStyle(
                      fontSize: lvlF,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF7BE0A8))),
            ),
          ],
          const SizedBox(height: 18),
          PopIn(
            delay: const Duration(milliseconds: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.api != null) ...[
                  RewardedAdButton(
                    api: widget.api!,
                    placement: 'result',
                    cfg: widget.cfg,
                    onRewarded: widget.onRewarded,
                  ),
                  const SizedBox(height: 10),
                ],
                GameButton.gold(
                  expand: true,
                  minHeight: btnH,
                  fontSize: btnF,
                  onPressed: () {
                    GameAudio.click();
                    widget.onBackHome();
                  },
                  child: Text(s('backHome')),
                ),
              ],
            ),
          ),
        ],
            ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Graphic header: epic win/lose artwork (bundled portraits of
  // the moment) with the floating medallion overlapping its
  // bottom edge. The old medallion-only top read as plain on
  // device (Dec 28) — the art carries the celebration.
  Widget _headerArt() {
    final rw = MediaQuery.sizeOf(context).width;
    final artH = (rw * 0.34).clamp(100.0, 140.0);
    final art =
        _won ? 'assets/art/result_win.jpg' : 'assets/art/result_lose.jpg';
    // Medallion width computed once here (its only caller is
    // below) so the stack height and the medallion can't drift.
    final mw = math.min(160.0, rw - 64);
    // The medallion hangs BELOW the photo with only a 6px tuck;
    // overlapping its center (the old layout) hid the artwork's
    // focal point on device (cup/loss icon over the face).
    const tuck = 6.0;
    return SizedBox(
      height: artH + mw * 0.68 - tuck,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: artH,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(art,
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      errorBuilder: (_, __, ___) =>
                          const ColoredBox(color: Color(0xFF3A2A12))),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0x59000000)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: artH - tuck,
            child: Center(child: _medallion(mw)),
          ),
        ],
      ),
    );
  }

  Widget _medallion(double mw) {
    final glow = _won ? GameColors.gold : const Color(0xFF8FA3BF);
    // mw is capped by window width in _headerArt so the medallion
    // fits narrow freeform windows too (the rays paint past it).
    final medS = (mw * 0.58).clamp(48.0, 94.0);
    return SizedBox(
      width: mw,
      height: mw * 0.68,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // Rays celebrate on wins only; the loss medallion
          // stays plain and somber (no festive motion on defeat).
          if (_won && !_reduceMotion)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _spin,
                builder: (_, __) => CustomPaint(
                  painter: _RaysPainter(
                      _spin.value * math.pi * 2,
                      _won
                          ? const Color(0xFFE8C767)
                          : const Color(0xFF8FA3BF)),
                ),
              ),
            ),
          AnimatedBuilder(
            animation: _float,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, _reduceMotion ? 0 : -5 * _float.value),
              child: child,
            ),
            child: Container(
              width: medS,
              height: medS,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: const Alignment(-0.35, -0.4),
                  radius: 1.15,
                  colors: _won
                      ? const [
                          Color(0xFFFFE9A8),
                          Color(0xFFE8B93C),
                          Color(0xFF9A6B12)
                        ]
                      : const [
                          Color(0xFF5A6B84),
                          Color(0xFF33405A),
                          Color(0xFF1C2434)
                        ],
                ),
                border: Border.all(
                    color: Colors.white.withAlpha(_won ? 200 : 90),
                    width: 2),
                boxShadow: [
                  BoxShadow(
                      color: glow.withAlpha(_won ? 110 : 60),
                      blurRadius: 26,
                      offset: const Offset(0, 6)),
                ],
              ),
              child: _won
                  ? Text('🏆', style: TextStyle(fontSize: medS * 0.52))
                  : SizedBox(
                      width: medS * 0.68,
                      height: medS * 0.68,
                      child: const CustomPaint(
                          painter: _CrackedCupPainter()),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scorePanel(int myPts, int theirPts, int diff) {
    // Continuous sizes tied to the window width (390px baseline).
    final rw3 = MediaQuery.sizeOf(context).width;
    final labF = (rw3 * 0.031).clamp(10.5, 12.0);
    final vsS = (rw3 * 0.103).clamp(32.0, 40.0);
    final barH = (rw3 * 0.021).clamp(6.0, 8.0);
    final marginF = (rw3 * 0.028).clamp(9.5, 11.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0x70000000),  // darker on glass for readability
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withAlpha(26)),
      ),
      child: Column(
        children: [
          Text(s('finalScore'),
              style: TextStyle(
                  fontSize: labF, color: const Color(0x99FFFFFF))),
          const SizedBox(height: 10),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _scoreCol(s('us'), myPts, _won),
                Container(
                  width: vsS,
                  height: vsS,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0x40000000),
                    border: Border.all(
                        color: _won
                            ? GameColors.gold.withAlpha(170)
                            : Colors.white24),
                  ),
                  child: Text('VS',
                      style: TextStyle(
                          fontSize: vsS * 0.3,
                          fontWeight: FontWeight.w900,
                          color: Color(0xB3FFFFFF))),
                ),
                _scoreCol(s('them'), theirPts, !_won),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (_, c) {
              final total = myPts + theirPts;
              final myShare = total == 0 ? 0.5 : myPts / total;
              return ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Row(
                  children: [
                    Container(
                        height: barH,
                        width: c.maxWidth * myShare,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(colors: [
                            Color(0xFFF3D27A),
                            Color(0xFFC99B3F),
                          ]),
                        )),
                    Container(
                        height: barH,
                        width: c.maxWidth * (1 - myShare),
                        color: const Color(0x33FFFFFF)),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Text(sf('margin_diff', [faNum(diff)]),
              style: TextStyle(
                  fontSize: marginF, color: const Color(0x99FFFFFF))),
        ],
      ),
    );
  }

  Widget _scoreCol(String label, int pts, bool lead) {
    // Continuous fonts tied to the window width (390px baseline).
    final rw4 = MediaQuery.sizeOf(context).width;
    final labF = (rw4 * 0.031).clamp(10.5, 12.0);
    final numF = (rw4 * 0.113).clamp(34.0, 44.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: labF, color: const Color(0x99FFFFFF))),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: pts.toDouble()),
          duration: _reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 750),
          builder: (_, v, __) => Text(faNum(v.round()),
              style: TextStyle(
                  fontSize: numF,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                  color: lead ? GameColors.gold : Colors.white,
                  shadows: lead
                      ? [
                          Shadow(
                              color: GameColors.gold.withAlpha(90),
                              blurRadius: 16)
                        ]
                      : const [])),
        ),
      ],
    );
  }

  Widget _playerRow(ResultPlayer p) {
    // Continuous sizes tied to the window width (390px baseline).
    final rw5 = MediaQuery.sizeOf(context).width;
    final avS = (rw5 * 0.108).clamp(34.0, 42.0);
    final nameF = (rw5 * 0.036).clamp(12.0, 14.0);
    final aiF = (rw5 * 0.023).clamp(8.0, 9.0);
    final smallF = (rw5 * 0.031).clamp(10.5, 12.0);
    final lvlF = (rw5 * 0.028).clamp(9.5, 11.0);
    final crownS = (rw5 * 0.077).clamp(24.0, 30.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.won
            ? GameColors.gold.withAlpha(38) // gold/15
            : const Color(0x40000000), // black/25
        borderRadius: BorderRadius.circular(16),
        border: p.won
            ? Border.all(color: GameColors.gold.withAlpha(128))
            : Border.all(color: Colors.white.withAlpha(18)),
      ),
      child: Row(
        children: [
          Opacity(
            opacity: p.won ? 1 : 0.75,
            child: AvatarWidget(avatar: p.avatar, frame: p.frame, size: avS),
          ),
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
                          style: TextStyle(
                              fontSize: nameF, fontWeight: FontWeight.bold)),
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
                        child: Text('AI',
                            style: TextStyle(
                                fontSize: aiF,
                                fontWeight: FontWeight.w800,
                                color: GameColors.aiGreen)),
                      ),
                    ],
                    if (p.seat == widget.you) ...[
                      const SizedBox(width: 4),
                      Text(s('you_paren'),
                          style: TextStyle(
                              fontSize: smallF, color: GameColors.gold)),
                    ],
                  ],
                ),
                Text(
                  sf('level_n', [faNum(p.levelAfter)]) +
                      '${p.levelAfter > p.levelBefore ? '  ${s('level_up_arrow')}' : ''}',
                  style: TextStyle(
                    fontSize: lvlF,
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
          // The end slot is always occupied so no row reads as a
          // hollow empty bar (device report Dec 28): reward
          // chips for a present winner, the absent note for a
          // seat the AI covered all match, the entry-fee loss
          // for a present loser, a quiet dash otherwise.
          if (p.bot)
            Text('—',
                style: TextStyle(
                    fontSize: smallF, color: const Color(0x66FFFFFF)))
          else if (!widget.offline && p.away)
            Text(s('result_absent'),
                style: TextStyle(
                    fontSize: smallF,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xB3FFFFFF)))
          else if (!widget.offline && p.won && (p.coins > 0 || p.xp > 0))
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('+${faNum(p.coins)}',
                        style: TextStyle(
                            fontSize: smallF,
                            fontWeight: FontWeight.w900,
                            color: GameColors.gold)),
                    const SizedBox(width: 4),
                    Coin(size: smallF + 2),
                  ],
                ),
                if (p.xp > 0)
                  Text(sf('xp_gain', [faNum(p.xp)]),
                      style: TextStyle(
                          fontSize: smallF, color: const Color(0xFF7BE0A8))),
              ],
            )
          else if (!widget.offline && !p.won && p.entryFee > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('−${faNum(p.entryFee)}',
                    style: TextStyle(
                        fontSize: smallF,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFFFF8A8A))),
                const SizedBox(width: 4),
                Opacity(opacity: 0.65, child: Coin(size: smallF + 2)),
              ],
            )
          else if (!widget.offline)
            Text('—',
                style: TextStyle(
                    fontSize: smallF, color: const Color(0x66FFFFFF))),
          if (p.won)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Container(
                width: crownS,
                height: crownS,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    colors: [Color(0xFFFFE9A8), Color(0xFFD9A62E)],
                  ),
                  border: Border.all(color: const Color(0x99FFFFFF)),
                ),
                child: Text('👑', style: TextStyle(fontSize: crownS * 0.47)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Falling-confetti rain drawn on canvas: one repaint per frame for
/// the whole field instead of rebuilding a stack of widgets.
/// Loss medallion icon: a cracked tea glass, the coffeehouse
/// counterpart to the win cup (replaces the playing-card emoji,
/// which rendered as an unrelated red glyph on device). Simple
/// bold stroke line-art so it reads at medallion size.
class _CrackedCupPainter extends CustomPainter {
  const _CrackedCupPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final glass = Paint()
      ..color = const Color(0xFFC7D3E4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // tea glass body (trapezoid, wide rim)
    final body = Path()
      ..moveTo(w * 0.24, h * 0.16)
      ..lineTo(w * 0.76, h * 0.16)
      ..lineTo(w * 0.67, h * 0.76)
      ..lineTo(w * 0.33, h * 0.76)
      ..close();
    canvas.drawPath(body, glass);
    // tea surface line
    canvas.drawLine(
        Offset(w * 0.29, h * 0.42), Offset(w * 0.71, h * 0.42), glass);
    // saucer
    canvas.drawLine(
        Offset(w * 0.16, h * 0.90), Offset(w * 0.84, h * 0.90), glass);
    // crack running down the middle
    final crack = Paint()
      ..color = const Color(0xFFE57373)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.05
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final crackPath = Path()
      ..moveTo(w * 0.53, h * 0.17)
      ..lineTo(w * 0.45, h * 0.36)
      ..lineTo(w * 0.59, h * 0.50)
      ..lineTo(w * 0.49, h * 0.66)
      ..lineTo(w * 0.55, h * 0.77);
    canvas.drawPath(crackPath, crack);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ConfettiPainter extends CustomPainter {
  final double t; // 0..1 loop position
  const _ConfettiPainter(this.t);

  static const _colors = [
    Color(0xFFE8C767),
    Color(0xFF5FE39B),
    Color(0xFFFF6A6A),
    Color(0xFF7CC4FF),
    Color(0xFFFFF1A8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final elapsed = t * 9000;
    for (var i = 0; i < 38; i++) {
      final dur = (3000 + (i % 3) * 1000).toDouble();
      final delay = (i % 9) * 250.0;
      var lt = (elapsed - delay) % dur;
      if (lt < 0) lt += dur;
      final p = lt / dur;
      final xFrac = ((i * 37) % 100) / 100;
      final drift = math.sin(p * 5 + i * 1.7) * 12;
      final x = xFrac * size.width + drift;
      final y = -24 + p * (size.height + 48);
      final s = 6.0 + (i % 4) * 2.5;
      final fade = p > 0.82 ? (1 - p) / 0.18 : 1.0;
      final paint = Paint()
        ..color = _colors[i % _colors.length]
            .withAlpha((fade.clamp(0.0, 1.0) * 255).round());
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p * (2 + (i % 3)) * 0.9 + i);
      if (i % 5 == 0) {
        canvas.drawCircle(Offset.zero, s * 0.45, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(-s / 2, -s * 0.8, s, s * 1.6),
              const Radius.circular(2)),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}

/// Slowly rotating sun rays behind the medallion.
class _RaysPainter extends CustomPainter {
  final double angle;
  final Color color;
  const _RaysPainter(this.angle, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < 12; i++) {
      final long = i.isEven;
      final len = r * (long ? 1.0 : 0.72);
      final half = r * (long ? 0.10 : 0.07);
      paint.color = color.withAlpha(long ? 36 : 18);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle + i * math.pi / 6);
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(len, -half)
        ..lineTo(len, half)
        ..close();
      canvas.drawPath(path, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter old) =>
      old.angle != angle || old.color != color;
}
