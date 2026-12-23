import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Card;

import '../core/game_audio.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import 'avatar_widget.dart';
import 'game_background.dart';
import 'game_cards.dart';
import 'ui_kit.dart';
import '../core/strings.dart';

/// Seat display info (web SeatInfo).
class TableSeatInfo {
  final int seat;
  final String name;
  final String avatar;
  final String frame;
  final int level;
  final int? publicId;
  final bool bot;
  final bool ai; // AI currently controlling this seat
  final String cardBack;

  TableSeatInfo({
    required this.seat,
    required this.name,
    required this.avatar,
    required this.frame,
    this.level = 1,
    this.publicId,
    this.bot = false,
    this.ai = false,
    required this.cardBack,
  });
}

class ChatMsg {
  final int id;
  final int seat;
  final String code;
  ChatMsg(this.id, this.seat, this.code);
}

int _rel(int seat, int you) => (seat - you + 4) % 4;

const _dir = <List<double>>[
  [0.0, 1.0],
  [1.0, 0.0],
  [0.0, -1.0],
  [-1.0, 0.0],
]; // rel -> unit vector (screen)

/// The poker table (web Table.tsx): top bar, felt with seats + trick,
/// hand fan, trump picker, quick chat, HakemReveal overlay.
class TableView extends StatefulWidget {
  final int you;
  final PlayerView game;
  final List<TableSeatInfo> seats; // indexed by absolute seat
  final List<(Color, Color)> felt2; // [f1, f2]
  final String myBack;
  /// Table artwork asset for this mode (offline / online match
  /// length), shown zoomed out (fit: contain) inside the felt so
  /// the whole table picture is visible with breathing room around
  /// the play area instead of being cropped full-bleed; null keeps
  /// the gradient felt.
  final String? tableArt;
  final String matchKey;
  final int startsInMs;
  final int? deadlineMs; // server epoch ms
  final int skewMs; // serverNow - clientNow
  final List<ChatMsg>? chat;
  final bool canResume;
  final void Function(Card) onPlay;
  final void Function(Suit) onTrump;
  final void Function(int seat) onProfile;
  final VoidCallback onMenu;
  final void Function(String code)? onChat;
  final VoidCallback? onResume;
  final bool showChat; // online only

  TableView({
    super.key,
    required this.you,
    required this.game,
    required this.seats,
    required this.felt2,
    required this.myBack,
    this.tableArt,
    required this.matchKey,
    required this.startsInMs,
    this.deadlineMs,
    this.skewMs = 0,
    this.chat,
    this.canResume = false,
    required this.onPlay,
    required this.onTrump,
    required this.onProfile,
    required this.onMenu,
    this.onChat,
    this.onResume,
    this.showChat = false,
  });

  @override
  State<TableView> createState() => _TableViewState();
}

class _Bubble {
  final int id;
  final int seat;
  final String text;
  const _Bubble(this.id, this.seat, this.text);
}

class _TableViewState extends State<TableView> {
  String? _selCardId; // tap-selected hand card (tap again / drag up = play)
  bool _revealDone = false;
  String? _revealKey;
  bool _collecting = false;
  Timer? _collectTimer;
  Timer? _tickTimer;

  // sound/anim transition tracking (web prev ref)
  int _pTrick = 0;
  int _pSeq = -1;
  Phase? _pPhase;
  int _pHandNo = 0;
  Suit? _pTrump;

  List<_Bubble> _bubbles = [];
  int? _lastChatId;
  bool _chatOpen = false;
  int _nowMs = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _revealKey = widget.matchKey;
    if (widget.deadlineMs != null) {
      _tickTimer = Timer.periodic(Duration(milliseconds: 100), (_) {
        if (mounted) setState(() => _nowMs = DateTime.now().millisecondsSinceEpoch);
      });
    }
  }

  @override
  void didUpdateWidget(TableView old) {
    super.didUpdateWidget(old);
    if (widget.matchKey != _revealKey) {
      _revealKey = widget.matchKey;
      _revealDone = false;
    }
    final g = widget.game;
    // trick collection + sound cues (web useEffect)
    if (g.phase == Phase.trickDone && _pPhase != Phase.trickDone) {
      setState(() => _collecting = false);
      _collectTimer?.cancel();
      _collectTimer = Timer(Duration(milliseconds: 650), () {
        if (!mounted) return;
        setState(() => _collecting = true);
        GameAudio.collect();
      });
    }
    if (g.phase != Phase.trickDone && _collecting) {
      setState(() => _collecting = false);
    }
    if (g.trick.length > _pTrick) {
      final last = g.trick.isEmpty ? null : g.trick.last;
      if (last != null && g.trump != null && last.card.s == g.trump) {
        GameAudio.trump();
      } else {
        GameAudio.playCard();
      }
    }
    if (g.handNo != _pHandNo && _pHandNo != 0) GameAudio.deal();
    if (g.trump != null && g.trump != _pTrump) {
      GameAudio.trump();
      GameAudio.deal();
    }
    if (g.phase == Phase.handDone && _pPhase != Phase.handDone) GameAudio.hand();
    if (g.phase == Phase.play && g.turn == widget.you && _pSeq != g.seq && _pSeq != -1) {
      GameAudio.turn();
    }
    _pTrick = g.trick.length;
    _pSeq = g.seq;
    _pPhase = g.phase;
    _pHandNo = g.handNo;
    _pTrump = g.trump;

    // chat bubbles
    final ch = widget.chat ?? <ChatMsg>[];
    if (_lastChatId == null) {
      _lastChatId = ch.isEmpty ? 0 : ch.last.id;
    } else {
      final fresh = ch.where((c) => c.id > _lastChatId!).toList();
      if (fresh.isNotEmpty) {
        _lastChatId = fresh.last.id;
        final add = fresh
            .map((c) => _Bubble(
                c.id,
                c.seat,
                quickChatText(c.code) ?? ''))
            .toList();
        setState(() => _bubbles = [..._bubbles, ...add]);
        final ids = add.map((a) => a.id).toSet();
        Timer(Duration(milliseconds: 3300), () {
          if (mounted) {
            setState(() =>
                _bubbles = _bubbles.where((b) => !ids.contains(b.id)).toList());
          }
        });
      }
    }
    // deadline ticker lifecycle
    if (widget.deadlineMs != null && _tickTimer == null) {
      _tickTimer = Timer.periodic(Duration(milliseconds: 100), (_) {
        if (mounted) setState(() => _nowMs = DateTime.now().millisecondsSinceEpoch);
      });
    } else if (widget.deadlineMs == null && _tickTimer != null) {
      _tickTimer?.cancel();
      _tickTimer = null;
    }
  }

  @override
  void dispose() {
    _collectTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final g = widget.game;
    final you = widget.you;
    final myTeam = teamOf(you);
    final showReveal = g.hakemReveal != null &&
        g.handNo == 1 &&
        g.phase == Phase.trump &&
        !_revealDone &&
        widget.startsInMs > 1500;
    final myTurn = !showReveal &&
        g.phase == Phase.play &&
        g.turn == you &&
        !widget.seats[you].ai;
    final trumpPick = g.phase == Phase.trump &&
        g.hakem == you &&
        !showReveal &&
        !widget.seats[you].ai;
    final turnSeat = g.phase == Phase.trump ? g.hakem : g.turn;

    double? frac;
    if (widget.deadlineMs != null) {
      final remaining = widget.deadlineMs! - (_nowMs + widget.skewMs);
      frac = remaining / 15000;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final availW = w - 16;
        final nCards = g.hand.isEmpty ? 1 : g.hand.length;
        // Card size/spacing are FIXED for the whole hand (based on a
        // full 13-card hand), never recomputed from the remaining
        // count — otherwise every played card re-spreads/re-sizes
        // the rest of the fan like a fresh deal.
        final refN = nCards > 13 ? nCards : 13;
        final cw = math.min(92.0, availW / (1 + (refN - 1) * 0.32));
        final step = refN > 1 ? (availW - cw) / (refN - 1) : 0.0;
        final tw = math.min(74.0, w * 0.19);
        final (f1, f2) = widget.felt2.isNotEmpty
            ? widget.felt2.first
            : (Color(0xFF1C7A52), Color(0xFF0D4A30));


        return Stack(
          children: [
            // (Table artwork is drawn zoomed-out inside the felt
            // below; the area behind the top bar / hand fan is the
            // page gradient, so the table reads as one object in
            // the play area with room around it.)
            Column(
              children: [
                // ---- top bar (dir ltr) ----
                Padding(
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        GameButton.ghost(
                          onPressed: () {
                            GameAudio.click();
                            widget.onMenu();
                          },
                          padding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          minHeight: 0,
                          fontSize: 18,
                          child: Text('☰', style: TextStyle(height: 1)),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 16, vertical: 6),
                          decoration: panelDecoration().copyWith(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(s('us'),
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0x99FFFFFF))),
                                  Text(faNum(g.handsWon[myTeam]),
                                      style: TextStyle(
                                          fontSize: 30,
                                          fontWeight: FontWeight.w900,
                                          color: GameColors.gold,
                                          height: 1.1)),
                                ],
                              ),
                              SizedBox(width: 18),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(s('them'),
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0x99FFFFFF))),
                                  Text(faNum(g.handsWon[1 - myTeam]),
                                      style: TextStyle(
                                          fontSize: 30,
                                          fontWeight: FontWeight.w900,
                                          height: 1.1)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                  color: Color(0x40000000),
                                  blurRadius: 4,
                                  offset: Offset(0, 1)),
                            ],
                          ),
                          child: g.trump == null
                              ? Text(s('ui_qmark'),
                                  style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF111111)))
                              : suitIcon(g.trump!, 26),
                        ),
                      ],
                    ),
                  ),
                ),

                // ---- felt ----
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: _felt(context, f1: f1, f2: f2, tw: tw,
                        turnSeat: turnSeat, frac: frac, showReveal: showReveal,
                        trumpPick: trumpPick),
                  ),
                ),

                // ---- AI takeover banner ----
                if (widget.seats[you].ai && g.phase != Phase.matchDone)
                  Container(
                    margin: EdgeInsets.fromLTRB(12, 0, 12, 4),
                    padding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: GameColors.aiBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Color(0x805FBF8F)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(s('ai_playing_for_you'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: GameColors.aiGreen)),
                        if (widget.canResume && widget.onResume != null)
                          GameButton.gold(
                            onPressed: widget.onResume,
                            padding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            minHeight: 0,
                            fontSize: 12,
                            child: Text(s('takeBack')),
                          ),
                      ],
                    ),
                  ),

                // ---- hand fan ----
                Container(
                  constraints:
                      BoxConstraints(minHeight: cw * 1.42 + 100),
                  padding: EdgeInsets.fromLTRB(0, 4, 0, 12),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 20,
                        child: myTurn
                            ? Text(s('your_turn_tap'),
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: GameColors.gold))
                            : null,
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: _handFan(g, cw, step, myTurn, g.handNo),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // ---- quick chat ----
            if (widget.showChat && widget.onChat != null)
              PositionedDirectional(
                bottom: cw * 1.42 + 48,
                end: 12,
                child: _chatButton(cw),
              ),

            // ---- trump selection ----
            if (trumpPick)
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, cw * 1.42 + 22),
                  child: Container(
                    padding: EdgeInsets.all(16),
                    decoration: panelDecoration(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(s('chooseTrump'),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: GameColors.gold)),
                        SizedBox(height: 12),
                        Row(
                          children: [
                            for (final s in suits)
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                      horizontal: 4),
                                  child: GameButton.ghost(
                                    onPressed: () => widget.onTrump(s),
                                    padding: EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: suitIcon(s, 36),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

          ],
        );
      },
    );
  }

  Widget _chatButton(double cw) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GameButton.ghost(
          onPressed: () {
            GameAudio.click();
            setState(() => _chatOpen = !_chatOpen);
          },
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minHeight: 0,
          fontSize: 18,
          child: Text('💬', style: TextStyle(height: 1)),
        ),
        if (_chatOpen)
          PositionedDirectional(
            bottom: 48,
            end: 0,
            child: Container(
              width: 224,
              padding: EdgeInsets.all(8),
              decoration: panelDecoration(),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                  childAspectRatio: 2.2,
                  children: [
                    for (final q in quickChat)
                      GameButton.ghost(
                        onPressed: () {
                          widget.onChat!(q.$1);
                          setState(() => _chatOpen = false);
                        },
                        padding: EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        minHeight: 0,
                        fontSize: 12,
                        child: Text(quickChatText(q.$1),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _handFan(PlayerView g, double cw, double step, bool myTurn, int handNo) {
    final legalSet = myTurn ? g.legal.map((c) => c.id).toSet() : <String>{};
    // Display sort: trump group at the right edge (descending when read
    // right-to-left), then alternating red/black suits. Cyclic order
    // [S,H,C,D] rotated to start at trump, then read in reverse, so
    // e.g. trump=spades shows [D,C,H,S] left-to-right. Within a group
    // ascending left-to-right (Ace at the right edge of its group).
    final trump = g.trump;
    const cyclic = [Suit.s, Suit.h, Suit.c, Suit.d];
    final start = trump == null ? 0 : cyclic.indexOf(trump);
    final groupOrder = [
      for (var k = 3; k >= 0; k--) cyclic[(start + k) % 4]
    ];
    final hand = [...g.hand]
      ..sort((x, y) {
        final ga = groupOrder.indexOf(x.s);
        final gb = groupOrder.indexOf(y.s);
        if (ga != gb) return ga.compareTo(gb);
        return x.r.compareTo(y.r);
      });
    if (hand.isEmpty) return SizedBox(height: cw * 1.42);
    final totalW = cw + step * (hand.length - 1);
    final n = hand.length;
    // The fan lives in a fixed 13-slot-wide box and stays centered in
    // it: when a card is played, every remaining card slides half a
    // step toward the gap (left cards right, right cards left) via
    // AnimatedPositioned, and the hand simply compacts by one step.
    final fixedW = math.max(totalW, cw + step * 12);
    final startX = (fixedW - totalW) / 2;
    final mid = (n - 1) / 2;
    final selId = myTurn ? _selCardId : null;
    return SizedBox(
      key: ValueKey('hand-$handNo'),
      width: fixedW,
      height: cw * 1.42 + 62,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < n; i++)
            Builder(builder: (context) {
              final c = hand[i];
              final legal = legalSet.contains(c.id);
              final selected = selId == c.id;
              final off = i - mid;
              final ang = off * 0.03; // fan rotation (rad)
              final dy = off * off * 1.1; // arc drop toward the ends
              void play() {
                setState(() => _selCardId = null);
                widget.onPlay(c);
              }

              return AnimatedPositioned(
                key: ValueKey(c.id),
                duration: Duration(milliseconds: 180),
                curve: Curves.easeOut,
                left: startX + i * step,
                top: dy - (selected ? 26 : (myTurn && legal ? 10 : 0)),
                child: _DealIn(
                  index: i,
                  card: c,
                  cw: cw,
                  legal: myTurn && legal,
                  // Grayed when not your turn; on your turn only the
                  // unplayable cards gray (trump-pick phase stays clear).
                  dim: g.phase != Phase.trump && (!myTurn || !legal),
                  themeId: widget.myBack,
                  isTrump: trump != null && c.s == trump,
                  fanAngle: ang,
                  selected: selected,
                  onTap: myTurn
                      ? () {
                          if (!legal) {
                            GameAudio.error();
                          } else if (selected) {
                            play();
                          } else {
                            GameAudio.click();
                            setState(() => _selCardId = c.id);
                          }
                        }
                      : null,
                  onDragPlay: myTurn
                      ? (legal ? play : () => GameAudio.error())
                      : null,
                ),
              );
            }),
        ],
      ),
    );
  }

  /// Tricks taken by [team] this hand, as one small stacked pile
  /// (reference-game style): each taken trick is one mini back
  /// rectangle and a newly taken trick slides UNDER the pile. The
  /// top rectangle (first taken trick) stays fixed and carries the
  /// count badge: tricks taken this hand (1, 2, 3...).
  ///
  /// Ours ([opponent] false): the pile sits toward the right and
  /// each newer trick shifts under it toward the left by only 20%
  /// of the width, so a sliver of every layer below stays visible.
  /// Opponents (true): the pile grows mainly DOWNWARD — newer
  /// tricks drift toward the left-down for the first few layers,
  /// then continue straight down.
  Widget _capturedPile(PlayerView g, int team, String backId,
      {required bool opponent}) {
    final n = g.tricksWon[team];
    if (n == 0) return const SizedBox.shrink();
    final item = shopItemById[backId];
    final c1 = parseHex(item?.color1 ?? '#0f4c3a');
    final c2 = parseHex(item?.color2 ?? '#062a20');
    final acc = parseHex(item?.accent ?? '#e8c767');
    const bw = 30.0;
    final bh = bw * 1.42;
    const stepX = bw * 0.20; // 20% of each lower rectangle peeks out
    const stepY = 2.5;
    const oppStepY = 8.0; // opponent pile: downward step per trick
    const oppMaxShift = 12.0; // left drift caps, then straight down
    final maxOppShift =
        opponent ? math.min((n - 1) * 4.0, oppMaxShift) : 0.0;
    final pileW = opponent ? bw + maxOppShift : bw + (n - 1) * stepX;
    final pileH = opponent ? bh + (n - 1) * oppStepY : bh + (n - 1) * stepY;
    Widget layer(bool top) {
      return Container(
        width: bw,
        height: bh,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c1, c2],
          ),
          border: Border.all(color: acc.withAlpha(210), width: 1.2),
          boxShadow: const [
            BoxShadow(
                color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: acc.withAlpha(140), width: 0.8),
            ),
            child: top
                ? Center(
                    child: Text('♠',
                        style: TextStyle(
                            fontSize: bw * 0.45,
                            height: 1,
                            color: acc.withAlpha(230))),
                  )
                : null,
          ),
        ),
      );
    }

    return SizedBox(
      width: pileW,
      height: pileH,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Deepest (newest, underneath) painted first; the first
          // taken trick stays on top at the right in both piles.
          // Ours: each newer layer is one 20% step further left.
          // Opponents: each newer layer steps down, drifting left
          // only until the cap, then continuing straight down.
          for (var i = n - 1; i >= 0; i--)
            Positioned(
              left: opponent
                  ? maxOppShift - math.min(i * 4.0, oppMaxShift)
                  : (n - 1 - i) * stepX,
              top: i * (opponent ? oppStepY : stepY),
              child: layer(i == 0),
            ),
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xD9000000),
                shape: BoxShape.circle,
                border: Border.all(color: GameColors.gold, width: 1.4),
              ),
              child: Text(faNum(n),
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: GameColors.gold,
                      height: 1)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _felt(BuildContext context,
      {required Color f1,
      required Color f2,
      required double tw,
      required int turnSeat,
      required double? frac,
      required bool showReveal,
      required bool trumpPick}) {
    final g = widget.game;
    final you = widget.you;
    final myTeam = teamOf(you);
    final winnerRel = g.trickWinner == null ? null : _rel(g.trickWinner!, you);
    final hasArt = widget.tableArt != null;

    return LayoutBuilder(builder: (context, c) {
      final fw = c.maxWidth;
      final fh = c.maxHeight;
      return Stack(
        children: [
          // felt surface + wooden rim
          Positioned.fill(
            child: Container(
              decoration: hasArt
                  ? const BoxDecoration()
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(36),
                      gradient: RadialGradient(
                        center: Alignment(0, -0.3), // ellipse 50% 35%
                        radius: 1.6,
                        colors: [f1, f2],
                        stops: [0, 0.85],
                      ),
                      boxShadow: [
                        BoxShadow(color: Color(0xFF3B2412), spreadRadius: 6, blurRadius: 0),
                        BoxShadow(color: Color(0xFF1A0F07), spreadRadius: 8, blurRadius: 0),
                        BoxShadow(
                            color: Color(0x80000000),
                            blurRadius: 16,
                            offset: Offset(0, 12)),
                      ],
                    ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: Stack(
                  children: [
                    // table artwork, camera pulled back: the whole
                    // picture fits inside the felt (contain) with a
                    // small margin on every side, never cropped.
                    if (hasArt)
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Image.asset(
                            widget.tableArt!,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    if (!hasArt)
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _FeltSheenPainter(),
                          child: SizedBox.expand(),
                        ),
                      ),
                    // inset vignette (inset 0 0 80px rgba(0,0,0,.55))
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment.center,
                            radius: 1.15,
                            colors: [
                              Colors.transparent,
                              Color(0x73000000),
                            ],
                            stops: [0.55, 1],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // hakem reveal overlay (covers the felt only, like web).
          // Painted UNDER the seats so profiles stay fully visible
          // above its dim layer; its card groups are also laid out
          // clear of every profile zone (see _HakemReveal).
          if (showReveal)
            Positioned.fill(
              child: _HakemReveal(
                mv: widget,
                onDone: () {
                  if (mounted) setState(() => _revealDone = true);
                },
              ),
            ),

          // seats
          for (var r = 0; r < 4; r++) _seatAt(r, (you + r) % 4, g, myTeam, turnSeat, frac, fh, fw),

          // Captured trick piles. Opponents: below the top seat,
          // slightly left of center, growing down-left then
          // straight down, clear of the top trick card. Ours: in
          // front of us toward the right side of the felt, below
          // the right partner, clear of the trick cards.
          Positioned(
            left: fw * 0.32,
            top: 94,
            child: _capturedPile(g, 1 - myTeam,
                widget.seats[(you + 2) % 4].cardBack,
                opponent: true),
          ),
          Positioned(
            right: 100,
            top: fh * 0.62,
            child: _capturedPile(g, myTeam,
                widget.seats[(you + 1) % 4].cardBack,
                opponent: false),
          ),

          // trick center
          Positioned(
            left: fw / 2,
            top: fh * 0.46,
            child: Transform.translate(
              offset: Offset(-tw / 2, -tw * 1.42 / 2),
              child: SizedBox(
                width: tw,
                height: tw * 1.42,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final p in g.trick)
                      Builder(builder: (context) {
                        final r = _rel(p.seat, you);
                        final dx = _dir[r][0];
                        final dy = _dir[r][1];
                        final offX = dx * tw * 0.65;
                        final offY = dy * tw * 0.65;
                        const rots = [-3.0, 7.0, 4.0, -8.0];
                        final rot = rots[r];
                        final cdx = winnerRel != null ? _dir[winnerRel][0] : 0.0;
                        final cdy = winnerRel != null ? _dir[winnerRel][1] : 0.0;
                        return Positioned(
                          left: tw / 2 - tw / 2 + offX,
                          top: tw * 1.42 / 2 - tw * 1.42 / 2 + offY,
                          child: _TrickCard(
                            key: ValueKey(p.card.id),
                            card: p.card,
                            w: tw,
                            dx: dx,
                            dy: dy,
                            rot: rot,
                            collecting: _collecting,
                            cx: cdx * 220,
                            cy: cdy * 220,
                            themeId: widget.seats[p.seat].cardBack,
                            isTrump: g.trump != null && p.card.s == g.trump,
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ),

          // trump waiting pill
          if (g.phase == Phase.trump && !trumpPick && !showReveal)
            Positioned(
              left: fw / 2,
              top: fh * 0.44,
              child: Transform.translate(
                offset: Offset(-0.5, -0.5), // replaced below
                child: _waitingPill(),
              ),
            ),

          // hand done panel
          if (g.phase == Phase.handDone && g.handResult != null)
            Positioned(
              left: fw * 0.11,
              width: fw * 0.78,
              top: fh * 0.44 - 40,
              child: _handDonePanel(g, myTeam),
            ),

        ],
      );
    });
  }

  Widget _waitingPill() {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Color(0x8C000000),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(sf('choosing_trump', [widget.seats[widget.game.hakem].name]),
          style: TextStyle(
              fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
    );
  }

  Widget _handDonePanel(PlayerView g, int myTeam) {
    final hr = g.handResult!;
    final teamName = hr.winnerTeam == myTeam ? s('us') : s('them');
    final a = hr.tricks[hr.winnerTeam];
    final b = hr.tricks[1 - hr.winnerTeam];
    return Container(
      padding: EdgeInsets.all(16),
      decoration: panelDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(sf('hand_won', [faNum(hr.handNo), teamName, faNum(a), faNum(b)]),
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: GameColors.gold)),
          SizedBox(height: 4),
          Text(hr.hakemTeamWon ? s('hakemStays') : s('hakemPasses'),
              style: TextStyle(fontSize: 12, color: Color(0xB3FFFFFF))),
        ],
      ),
    );
  }

  Widget _seatAt(int r, int seat, PlayerView g, int myTeam, int turnSeat, double? frac, double fh, double fw) {
    final s = widget.seats[seat];
    final active = turnSeat == seat &&
        (g.phase == Phase.play || g.phase == Phase.trump);
    final bubble = _bubbles.where((b) => b.seat == seat).toList();
    Widget seatView = _SeatView(
      info: s,
      mine: teamOf(seat) == myTeam,
      isHakem: g.hakem == seat,
      active: active,
      frac: active ? frac : null,
      bubble: bubble.isEmpty ? null : bubble.first.text,
      onTap: () => widget.onProfile(seat),
    );
    switch (r) {
      case 0:
        return Positioned(left: 6, bottom: 6, child: seatView);
      case 1:
        return Positioned(right: 6, top: fh * 0.34, child: seatView);
      case 2:
        return Positioned(left: fw / 2 - 42, top: 8, child: seatView);
      default:
        return Positioned(left: 6, top: fh * 0.34, child: seatView);
    }
  }
}

class _FeltSheenPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Color(0x05FFFFFF) // rgba(255,255,255,.018)
      ..strokeWidth = 1;
    final step = 3.0;
    final diag = size.width + size.height;
    for (var d = -diag; d < diag; d += step) {
      final p = Path()
        ..moveTo(d, 0)
        ..lineTo(d + size.height * 0.3, size.height);
      canvas.drawPath(p, paint);
    }
    // soft top light (radial white .07)
    final rect = Offset.zero & size;
    final grad = RadialGradient(
      center: Alignment(0, -0.85),
      radius: 1.2,
      colors: [
        Colors.white.withAlpha(18),
        Colors.white.withAlpha(0),
      ],
      stops: [0, 0.65],
    );
    canvas.drawRect(rect, Paint()..shader = grad.createShader(rect));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Seat block (web SeatView): avatar with hakem crown + AI badge
/// and the name pill. No card indicators are shown under profiles.
class _SeatView extends StatelessWidget {
  final TableSeatInfo info;
  final bool mine;
  final bool isHakem;
  final bool active;
  final double? frac;
  final String? bubble;
  final VoidCallback onTap;

  const _SeatView({
    required this.info,
    required this.mine,
    required this.isHakem,
    required this.active,
    this.frac,
    this.bubble,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    const size = 46.0;
    Widget avatarBtn = GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (active && frac != null)
            CustomPaint(
              size: Size(size + 12, size + 12),
              painter: _TimerRingPainter(frac!.clamp(0, 1)),
            ),
          if (active && frac == null) const _TurnPulseRing(size: size),
          AvatarWidget(avatar: info.avatar, frame: info.frame, size: size),
        ],
      ),
    );
    return SizedBox(
      width: 84,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              avatarBtn,
              if (bubble != null)
                PositionedDirectional(
                  top: -36,
                  start: 0,
                  end: 0,
                  child: Center(child: _BubblePill(text: bubble!)),
                ),
              if (isHakem)
                PositionedDirectional(
                  top: -6,
                  end: -6,
                  child: _CrownBadge(),
                ),
              if (info.ai)
                PositionedDirectional(
                  bottom: -6,
                  start: 0,
                  end: 0,
                  child: Center(
                    child: SizedBox(
                      width: 26,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: GameColors.aiBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Color(0x995FBF8F)),
                        ),
                        child: Text('AI',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                height: 1.4,
                                color: GameColors.aiGreen)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 6),
          Container(
            constraints: BoxConstraints(maxWidth: 84),
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: mine
                  ? GameColors.gold.withAlpha(230)
                  : Color(0x73000000),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(info.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    height: 1.5,
                    color: mine ? Color(0xFF2A1D00) : Colors.white)),
          ),
        ],
      ),
    );
  }
}

class _CrownBadge extends StatelessWidget {
  const _CrownBadge();

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: GameColors.gold,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      child: Text('👑', style: TextStyle(fontSize: 13, height: 1)),
    );
  }
}

class _BubblePill extends StatelessWidget {
  final String text;
  const _BubblePill({required this.text});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 3200),
      curve: Curves.linear,
      builder: (_, t, child) {
        double scale, opacity;
        if (t < 0.15) {
          scale = 0.6 + 0.4 * (t / 0.15);
          opacity = t / 0.15;
        } else if (t < 0.85) {
          scale = 1;
          opacity = 1;
        } else {
          final k = (t - 0.85) / 0.15;
          scale = 1;
          opacity = 1 - k;
        }
        return Opacity(
          opacity: opacity.clamp(0, 1),
          child: Transform.scale(
              scale: scale,
              child: Transform.translate(
                  offset: Offset(0, t > 0.85 ? -6 * ((t - 0.85) / 0.15) : 0),
                  child: child)),
        );
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1B2B22))),
      ),
    );
  }
}

class _TimerRingPainter extends CustomPainter {
  final double frac;
  const _TimerRingPainter(this.frac);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 6 + 3; // size/2 + 3 in web coords
    final bg = Paint()
      ..color = Color(0x59000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    final danger = frac < 0.33;
    final fg = Paint()
      ..color = danger ? Color(0xFFFF6B5E) : Color(0xFFE8C767)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, r, bg);
    canvas.drawArc(Rect.fromCircle(center: center, radius: r),
        -math.pi / 2, frac * 2 * math.pi, false, fg);
  }

  @override
  bool shouldRepaint(covariant _TimerRingPainter old) => old.frac != frac;
}

/// pulseRing 1.4s infinite (web .turnring): gold ring expanding + fading.
class _TurnPulseRing extends StatefulWidget {
  final double size;
  const _TurnPulseRing({required this.size});

  @override
  State<_TurnPulseRing> createState() => _TurnPulseRingState();
}

class _TurnPulseRingState extends State<_TurnPulseRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        // shadow spread 0->7, alpha .5->0 with 0/50/100 keyframes
        final phase = t < 0.5 ? t * 2 : 1 - (t - 0.5) * 2;
        return Container(
          width: widget.size + 14,
          height: widget.size + 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0xFFE8C767)
                    .withAlpha(((1 - phase) * 128).round()),
                blurRadius: 0,
                spreadRadius: phase * 7,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Golden burst ring + rays while a trump card lands on the table.
class _TrumpBurstPainter extends CustomPainter {
  final double t; // enter progress 0..1
  const _TrumpBurstPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - t).clamp(0.0, 1.0);
    if (fade <= 0) return;
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = math.max(size.width, size.height) * 0.95;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 + 3 * fade
      ..color = Color(0xFFE8C767).withAlpha((230 * fade).round());
    canvas.drawCircle(c, maxR * (0.45 + 0.55 * t), ring);
    final ray = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = Color(0xFFFFD98A).withAlpha((220 * fade).round());
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6 + t * 0.6;
      final r1 = maxR * (0.55 + 0.35 * t);
      final r2 = r1 + maxR * 0.22 * fade;
      canvas.drawLine(
        Offset(c.dx + r1 * math.cos(a), c.dy + r1 * math.sin(a)),
        Offset(c.dx + r2 * math.cos(a), c.dy + r2 * math.sin(a)),
        ray,
      );
    }
  }

  @override
  bool shouldRepaint(_TrumpBurstPainter old) => old.t != t;
}

/// Trick card with playFrom enter + collect exit animations.
class _TrickCard extends StatefulWidget {
  final Card card;
  final double w;
  final double dx;
  final double dy;
  final double rot;
  final bool collecting;
  final double cx;
  final double cy;
  final String themeId;
  final bool isTrump;

  const _TrickCard({
    super.key,
    required this.card,
    required this.w,
    required this.dx,
    required this.dy,
    required this.rot,
    required this.collecting,
    required this.cx,
    required this.cy,
    required this.themeId,
    this.isTrump = false,
  });

  @override
  State<_TrickCard> createState() => _TrickCardState();
}

class _TrickCardState extends State<_TrickCard>
    with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
      vsync: this, duration: Duration(milliseconds: 320))
    ..forward();
  late final AnimationController _collect = AnimationController(
      vsync: this, duration: Duration(milliseconds: 500));

  @override
  void didUpdateWidget(_TrickCard old) {
    super.didUpdateWidget(old);
    if (widget.collecting && !old.collecting) _collect.forward();
    if (!widget.collecting && old.collecting) _collect.reset();
  }

  @override
  void dispose() {
    _enter.dispose();
    _collect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final enterCurve = Cubic(0.2, 0.8, 0.3, 1);
    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _collect]),
      builder: (_, child) {
        final e = enterCurve.transform(_enter.value);
        final c = Curves.easeIn.transform(_collect.value);
        final fromX = widget.dx * 150 * (1 - e);
        final fromY = widget.dy * 150 * (1 - e);
        final scaleVal = 0.8 + 0.2 * e;
        final pop = widget.isTrump ? 0.20 * math.sin(e * math.pi) : 0.0;
        final rotDeg = widget.rot * 3 * (1 - e) + widget.rot * e;
        final opacity = 0.2 + 0.8 * e;
        final cx = widget.cx * c;
        final cy = widget.cy * c;
        final cScale = 1 - 0.5 * c;
        final cRot = 25.0 * c;
        final cOpacity = 1 - c;
        final core = Opacity(
          opacity: (opacity * cOpacity).clamp(0, 1),
          child: Transform.translate(
            offset: Offset(fromX + cx, fromY + cy),
            child: Transform.rotate(
              angle: (rotDeg + cRot) * math.pi / 180,
              child: Transform.scale(
                scale: (scaleVal + pop) * cScale,
                child: child,
              ),
            ),
          ),
        );
        if (!widget.isTrump) return core;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            core,
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _TrumpBurstPainter(_enter.value),
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ],
        );
      },
      child: CardFace(card: widget.card, w: widget.w, themeId: widget.themeId, isTrump: widget.isTrump),
    );
  }
}

/// Hand card with dealIn entrance (web: .45s, stagger 45ms, from -260px).
class _DealIn extends StatelessWidget {
  final int index;
  final Card card;
  final double cw;
  final bool legal;
  final bool dim;
  final VoidCallback? onTap;
  final String? themeId;
  final bool isTrump;
  final double fanAngle;
  final bool selected;
  final VoidCallback? onDragPlay;

  const _DealIn({
    required this.index,
    required this.card,
    required this.cw,
    required this.legal,
    required this.dim,
    required this.onTap,
    this.themeId,
    this.isTrump = false,
    this.fanAngle = 0,
    this.selected = false,
    this.onDragPlay,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final delay = Duration(milliseconds: math.min(index, 12) * 45);
    return TweenAnimationBuilder<double>(
      key: ValueKey('deal-${card.id}'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 450) + delay,
      curve: Curves.easeOut,
      builder: (ctx, raw, child) {
        // delay phase: hold at start state
        final t = ((raw * (450 + delay.inMilliseconds) - delay.inMilliseconds) /
                450)
            .clamp(0.0, 1.0);
        final e = Cubic(0.2, 0.8, 0.3, 1).transform(t);
        return Opacity(
          opacity: e.clamp(0, 1),
          child: Transform.translate(
            offset: Offset((6 - index) * 12 * (1 - e), -260 * (1 - e)),
            child: Transform.scale(
                scale: 0.4 + 0.6 * e, child: child),
          ),
        );
      },
      child: Draggable<Card>(
        data: card,
        maxSimultaneousDrags: onTap == null ? 0 : 1,
        feedbackOffset: Offset(-cw * 0.54, -cw * 0.77),
        feedback: Transform.rotate(
          angle: fanAngle,
          child: CardFace(
              card: card,
              w: cw * 1.08,
              legal: true,
              themeId: themeId,
              isTrump: isTrump),
        ),
        childWhenDragging: Opacity(
          opacity: 0.35,
          child: CardFace(
              card: card,
              w: cw,
              legal: legal,
              dim: dim,
              themeId: themeId,
              isTrump: isTrump),
        ),
        onDragEnd: (d) {
          if (d.offset.dy < -90) onDragPlay?.call();
        },
        child: AnimatedRotation(
          duration: Duration(milliseconds: 180),
          turns: fanAngle / (2 * 3.14159),
          child: Transform.scale(
            scale: selected ? 1.06 : 1.0,
            child: GestureDetector(
              onTap: onTap,
              child: CardFace(
                  card: card,
                  w: cw,
                  legal: legal,
                  dim: dim,
                  themeId: themeId,
                  isTrump: isTrump),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hakem reveal overlay (web HakemReveal): cards dealt per seat every
/// 150ms; title switches when done; last 6 per seat shown.
class _HakemReveal extends StatefulWidget {
  final TableView mv;
  final VoidCallback onDone;

  const _HakemReveal({required this.mv, required this.onDone});

  @override
  State<_HakemReveal> createState() => _HakemRevealState();
}

class _HakemRevealState extends State<_HakemReveal> {
  int _idx = 0;
  Timer? _timer;
  Timer? _doneTimer;

  List<PlayedCard> get _reveal => widget.mv.game.hakemReveal!;

  @override
  void initState() {
    super.initState();
    GameAudio.deal();
    final len = _reveal.length;
    _timer = Timer.periodic(Duration(milliseconds: 150), (_) {
      if (!mounted) return;
      setState(() {
        if (_idx + 1 >= len) {
          _timer?.cancel();
          _idx = len;
        } else {
          if (_idx % 2 == 0) GameAudio.playCard();
          _idx++;
        }
      });
    });
    _doneTimer = Timer(Duration(milliseconds: len * 150 + 1700), () {
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _doneTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final mv = widget.mv;
    final g = mv.game;
    final done = _idx >= _reveal.length;
    final hk = mv.seats[g.hakem];
    final shown = _reveal.take(_idx).toList();
    const cw = 46.0;
    final ch = cw * 1.42;

    Widget seatCards(int r) {
      final seat = (mv.you + r) % 4;
      final cards = shown.where((x) => x.seat == seat).toList();
      final last6 = cards.length > 6 ? cards.sublist(cards.length - 6) : cards;
      final horizontal = r % 2 == 0;
      final wdt = horizontal
          ? (last6.isEmpty ? 0.0 : cw + (last6.length - 1) * (cw - 26))
          : cw;
      final hgt = horizontal
          ? ch
          : (last6.isEmpty ? 0.0 : ch + (last6.length - 1) * (ch - 42));
      return SizedBox(
        width: wdt,
        height: hgt,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < last6.length; i++)
              Positioned(
                left: horizontal ? i * (cw - 26) : 0,
                top: horizontal ? 0 : i * (ch - 42),
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('${last6[i].card.id}-$i'),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  builder: (_, t, child) => Opacity(
                    opacity: t.clamp(0, 1),
                    child: Transform.translate(
                        offset: Offset(0, -60 * (1 - t)), child: child),
                  ),
                  // Privacy: only OUR dealt cards are face-up.
                  // Every other seat shows just the card back, so
                  // nobody else's hand can be read during the deal.
                  child: r == 0
                      ? CardFace(
                          card: last6[i].card,
                          w: cw,
                          themeId: widget.mv.seats[seat].cardBack,
                          legal: done &&
                              last6[i].card.r == 14 &&
                              seat == g.hakem,
                        )
                      : CardBack(
                          w: cw, backId: widget.mv.seats[seat].cardBack),
                ),
              ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final fh = c.maxHeight;
        // Geometry that keeps every dealt group clear of the seat
        // profiles (fixed-size zones at the felt edges) and of the
        // other groups, on any felt height:
        // - top row sits below the top profile (worst case it ends
        //   at y=94 with its turn ring, so the row starts at 98);
        // - side columns sit 8px inside the side profiles (their
        //   zone ends 90px from each edge) and share the middle
        //   band, vertically centered between the top row and our
        //   row with room left for the title underneath them;
        // - our row is centered at the bottom, clear of our own
        //   bottom-left profile;
        // - the title goes in the empty band between the side
        //   columns and our row, overlapping nothing.
        const topRowTop = 98.0;
        final sideHalfMax = (ch + 5 * (ch - 42)) / 2; // 6 cards shown
        final bottomRowTop = fh - 16 - ch;
        final lowC = topRowTop + ch + sideHalfMax + 6;
        final highC = bottomRowTop - sideHalfMax - 24;
        final sideCenterY = (lowC + highC) / 2;
        final alignY = fh > 0
            ? (sideCenterY / fh * 2 - 1).clamp(-0.85, 0.85).toDouble()
            : 0.0;
        final titleCenterY =
            (sideCenterY + sideHalfMax + bottomRowTop) / 2;
        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: Color(0x59000000)), // black/35
            ),
            // our cards (rel 0), face-up, bottom center
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Center(child: seatCards(0)),
            ),
            // right partner (rel 1), backs only, inside the
            // right profile zone
            Positioned(
              right: 98,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment(1, alignY),
                child: seatCards(1),
              ),
            ),
            // top opponent (rel 2), backs only, below the top
            // profile
            Positioned(
              left: 0,
              right: 0,
              top: topRowTop,
              child: Center(child: seatCards(2)),
            ),
            // left opponent (rel 3), backs only, inside the left
            // profile zone
            Positioned(
              left: 98,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment(-1, alignY),
                child: seatCards(3),
              ),
            ),
            // Title last (top layer of the overlay) in the empty
            // band between the side columns and our row: it
            // touches no cards and no profiles.
            PositionedDirectional(
              top: titleCenterY - 10,
              start: 0,
              end: 0,
              child: Text(
                done ? sf('became_hakem', [hk.name]) : s('dealing'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: GameColors.gold),
              ),
            ),
          ],
        );
      },
    );
  }
}
