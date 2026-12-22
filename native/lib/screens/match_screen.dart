import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Card;

import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../game/hokm_ai.dart';
import '../game/hokm_engine.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';

class _SeatInfo {
  final int seat;
  final String name;
  final String avatar;
  final String frame;
  final bool isBot;
  const _SeatInfo(this.seat, this.name, this.avatar, this.frame, this.isBot);
}

/// Offline match vs 3 AI (same flow as web useOfflineMatch): human is
/// seat 0, partner is seat 2. AI turns advance on a 120ms timer with
/// human-paced pauses between plays.
class OfflineMatchScreen extends StatefulWidget {
  final Me me;
  final int handsLength; // 3 | 5 | 7
  final AiLevel level;

  const OfflineMatchScreen({
    super.key,
    required this.me,
    required this.handsLength,
    required this.level,
  });

  @override
  State<OfflineMatchScreen> createState() => _OfflineMatchScreenState();
}

const _botPool = <(String, String)>[
  ('بهرام', 'av_wolf'),
  ('شیرین', 'av_owl'),
  ('آرش', 'av_bear'),
  ('نیلوفر', 'av_cat'),
  ('کاوه', 'av_lion'),
  ('مهرناز', 'av_eagle'),
];

String _rankLabel(int r) => switch (r) {
      14 => 'A',
      13 => 'K',
      12 => 'Q',
      11 => 'J',
      _ => faNum(r),
    };

class _OfflineMatchScreenState extends State<OfflineMatchScreen> {
  late GameState _st;
  late List<_SeatInfo> _seats;
  Timer? _timer;
  DateTime _pauseUntil = DateTime.now();
  bool _finished = false;
  bool _showResult = false;

  _SeatInfo _seat(int seat) => _seats[seat];
  String _name(int seat) => _seats[seat].name;

  List<_SeatInfo> _makeSeats() {
    final pool = List<(String, String)>.from(_botPool)..shuffle(Random());
    return [
      _SeatInfo(0, widget.me.username, widget.me.avatar, widget.me.frame, false),
      for (var i = 0; i < 3; i++)
        _SeatInfo(i + 1, pool[i].$1, pool[i].$2, 'fr_basic', true),
    ];
  }

  void _newGame({required bool reshuffleBots}) {
    _st = createGame(widget.handsLength);
    if (reshuffleBots) _seats = _makeSeats();
    _finished = false;
    _showResult = false;
    _pauseUntil = DateTime.now().add(Duration(
        milliseconds: 3000 + (_st.hakemReveal?.length ?? 4) * 150));
  }

  @override
  void initState() {
    super.initState();
    _seats = _makeSeats();
    _newGame(reshuffleBots: false);
    _timer = Timer.periodic(const Duration(milliseconds: 120), _tick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick(Timer _) {
    if (!mounted || _finished) return;
    final now = DateTime.now();
    if (now.isBefore(_pauseUntil)) return;
    final s = _st;
    try {
      if (s.phase == Phase.trickDone) {
        resolveTrick(s);
        GameAudio.collect();
        if (s.phase == Phase.handDone) {
          _pauseUntil = now.add(const Duration(milliseconds: 4500));
        } else if (s.phase == Phase.matchDone) {
          _pauseUntil = now.add(const Duration(milliseconds: 2200));
        }
      } else if (s.phase == Phase.handDone) {
        nextHand(s);
        _pauseUntil = now.add(const Duration(milliseconds: 2600));
      } else if (s.phase == Phase.matchDone) {
        _finished = true;
        _showResult = true;
        if (s.winnerTeam == 0) {
          GameAudio.win();
        } else {
          GameAudio.lose();
        }
      } else if (s.phase == Phase.trump) {
        if (s.hakem == 0) return; // waiting for the player
        chooseTrump(s, s.hakem, aiTrump(s.hands[s.hakem], widget.level));
        GameAudio.trump();
        _pauseUntil = now.add(const Duration(milliseconds: 1800));
      } else if (s.phase == Phase.play) {
        if (s.turn == 0 || s.turn == -1) return;
        playCard(s, s.turn, aiPlay(viewFor(s, s.turn), widget.level));
        GameAudio.playCard();
        _pauseUntil = now.add(Duration(
            milliseconds: s.phase == Phase.trickDone ? 1500 : 650));
      } else {
        return;
      }
    } catch (_) {
      return;
    }
    if (mounted) setState(() {});
  }

  void _playCard(Card c) {
    if (_finished) return;
    final s = _st;
    if (s.phase != Phase.play || s.turn != 0) return;
    try {
      playCard(s, 0, c);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(
        Duration(milliseconds: s.phase == Phase.trickDone ? 1500 : 650));
    GameAudio.playCard();
    setState(() {});
  }

  void _chooseTrump(Suit suit) {
    final s = _st;
    if (s.phase != Phase.trump || s.hakem != 0) return;
    try {
      chooseTrump(s, 0, suit);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(const Duration(milliseconds: 1800));
    GameAudio.trump();
    setState(() {});
  }

  void _restart() {
    setState(() => _newGame(reshuffleBots: true));
  }

  Alignment _alignForSeat(int seat) => switch (seat) {
        0 => Alignment.bottomCenter,
        1 => Alignment.centerRight,
        2 => Alignment.topCenter,
        _ => Alignment.centerLeft,
      };

  String _bannerText() {
    final s = _st;
    switch (s.phase) {
      case Phase.trump:
        return s.hakem == 0
            ? 'شما حاکم هستید؛ حکم را انتخاب کنید'
            : 'حاکم: ${_name(s.hakem)} — در حال انتخاب حکم…';
      case Phase.play:
        return s.turn == 0 ? 'نوبت شماست' : '${_name(s.turn)} در حال بازی…';
      case Phase.trickDone:
        return 'تریک را ${_name(s.trickWinner ?? s.leader)} برد';
      case Phase.handDone:
        final hr = s.handResult;
        return hr == null
            ? 'دست تمام شد'
            : (hr.winnerTeam == 0 ? 'دست را شما بردید' : 'دست را حریف برد');
      case Phase.matchDone:
        return s.winnerTeam == 0 ? 'پیروزی!' : 'بازی تمام شد';
    }
  }

  @override
  Widget build(BuildContext context) {
    return GameBackground(
      child: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _topBar(),
                _seatBadge(_seat(2)),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      children: [
                        SizedBox(
                            width: 92,
                            child: Center(child: _seatBadge(_seat(3)))),
                        Expanded(child: _centerTrick()),
                        SizedBox(
                            width: 92,
                            child: Center(child: _seatBadge(_seat(1)))),
                      ],
                    ),
                  ),
                ),
                _banner(),
                _playerRow(),
                _handArea(),
                const SizedBox(height: 8),
              ],
            ),
            if (_showResult) _resultOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    final s = _st;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back, color: Colors.white70),
            tooltip: 'بازگشت',
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: panelDecoration(),
              child: Text(
                'دست ${faNum(s.handNo)}  •  دست‌ها: ${faNum(s.handsWon[0])} — ${faNum(s.handsWon[1])}  •  تریک‌ها: ${faNum(s.tricksWon[0])} — ${faNum(s.tricksWon[1])}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _seatBadge(_SeatInfo info) {
    final s = _st;
    final isTurn = s.turn == info.seat &&
        (s.phase == Phase.play || s.phase == Phase.trump);
    final isHakem = s.hakem == info.seat;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: isTurn ? GameColors.gold : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: AvatarWidget(
              avatar: info.avatar, frame: info.frame, size: 40),
        ),
        const SizedBox(height: 4),
        Text(
          info.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        Text(
          isHakem
              ? '👑 حاکم'
              : '${faNum(s.hands[info.seat].length)} برگ',
          style: TextStyle(
              fontSize: 11,
              color: isHakem ? GameColors.gold : Colors.white54),
        ),
      ],
    );
  }

  Widget _centerTrick() {
    final s = _st;
    return Stack(
      children: [
        if (s.trump != null)
          Align(
            alignment: Alignment.center,
            child: Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: GameColors.panel,
                shape: BoxShape.circle,
                border: Border.all(color: GameColors.gold, width: 2),
              ),
              child: Text(
                s.trump!.symbol,
                style: TextStyle(
                  fontSize: 23,
                  color: s.trump!.isRed
                      ? const Color(0xFFFF6A6A)
                      : Colors.white,
                ),
              ),
            ),
          ),
        for (final p in s.trick)
          Align(
            alignment: _alignForSeat(p.seat),
            child: _playingCard(
              p.card,
              width: 54,
              height: 76,
              highlighted:
                  s.phase == Phase.trickDone && s.trickWinner == p.seat,
            ),
          ),
        if (s.trick.isEmpty && s.phase == Phase.handDone && s.handResult != null)
          Align(
            alignment: Alignment.center,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: panelDecoration(highlighted: true),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.handResult!.winnerTeam == 0
                        ? 'دست را شما بردید'
                        : 'دست را حریف برد',
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: GameColors.gold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'تریک‌ها: ${faNum(s.handResult!.tricks[0])} — ${faNum(s.handResult!.tricks[1])}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
        if (s.phase == Phase.matchDone)
          const Align(
            alignment: Alignment.center,
            child: Text('🏆', style: TextStyle(fontSize: 44)),
          ),
      ],
    );
  }

  Widget _banner() {
    final s = _st;
    final choosingTrump = s.phase == Phase.trump && s.hakem == 0;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: panelDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _bannerText(),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: GameColors.gold),
          ),
          if (choosingTrump) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final suit in suits)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _chooseTrump(suit),
                      child: Container(
                        width: 50,
                        height: 50,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0x40000000),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: GameColors.gold, width: 1.5),
                        ),
                        child: Text(
                          suit.symbol,
                          style: TextStyle(
                            fontSize: 26,
                            color: suit.isRed
                                ? const Color(0xFFFF6A6A)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _playerRow() {
    final s = _st;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          AvatarWidget(
              avatar: widget.me.avatar, frame: widget.me.frame, size: 30),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              widget.me.username,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Colors.white),
            ),
          ),
          if (s.hakem == 0) ...[
            const SizedBox(width: 8),
            const Text('👑 حاکم',
                style: TextStyle(fontSize: 12, color: GameColors.gold)),
          ],
          const Spacer(),
          Text('${faNum(s.hands[0].length)} برگ',
              style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _handArea() {
    final s = _st;
    final hand = s.hands[0];
    final myTurn = s.phase == Phase.play && s.turn == 0;
    final legal = myTurn ? legalCards(s, 0).toSet() : const <Card>{};
    if (hand.isEmpty) return const SizedBox(height: 104);
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        itemCount: hand.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final c = hand[i];
          final isLegal = legal.contains(c);
          return Transform.translate(
            offset: Offset(0, isLegal ? -8 : 0),
            child: Opacity(
              opacity: myTurn && !isLegal ? 0.45 : 1,
              child: _playingCard(
                c,
                width: 60,
                height: 86,
                highlighted: isLegal,
                isTrumpCard: c.s == s.trump,
                onTap: myTurn && isLegal ? () => _playCard(c) : null,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _playingCard(
    Card card, {
    required double width,
    required double height,
    bool highlighted = false,
    bool isTrumpCard = false,
    VoidCallback? onTap,
  }) {
    final color =
        card.s.isRed ? const Color(0xFFC3202B) : const Color(0xFF161616);
    final borderColor = highlighted
        ? GameColors.gold
        : isTrumpCard
            ? GameColors.gold2
            : const Color(0xFF9A8B6A);
    final body = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFFF8F1DC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: borderColor, width: highlighted ? 3 : 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _rankLabel(card.r),
            style: TextStyle(
                fontSize: width * 0.34,
                fontWeight: FontWeight.w900,
                color: color,
                height: 1),
          ),
          Text(
            card.s.symbol,
            style: TextStyle(fontSize: width * 0.44, color: color, height: 1.1),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: body,
      ),
    );
  }

  Widget _resultOverlay() {
    final s = _st;
    final win = s.winnerTeam == 0;
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xB3000000),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.all(24),
            decoration: panelDecoration(highlighted: true),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(win ? '🏆' : '😔', style: const TextStyle(fontSize: 52)),
                const SizedBox(height: 8),
                Text(
                  win ? 'پیروزی!' : 'باخت',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: win ? GameColors.gold : Colors.white),
                ),
                const SizedBox(height: 8),
                Text(
                  'نتیجه دست‌ها: ${faNum(s.handsWon[0])} — ${faNum(s.handsWon[1])}',
                  style: const TextStyle(fontSize: 14, color: Colors.white70),
                ),
                if (s.handResult != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'تریک‌های دست آخر: ${faNum(s.handResult!.tricks[0])} — ${faNum(s.handResult!.tricks[1])}',
                    style: const TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _restart,
                  style: FilledButton.styleFrom(
                    backgroundColor: GameColors.gold,
                    foregroundColor: const Color(0xFF2A1D00),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 28, vertical: 12),
                  ),
                  child: const Text('بازی دوباره',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('بازگشت به خانه',
                      style: TextStyle(color: Colors.white60)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
