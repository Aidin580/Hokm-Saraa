import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Card;
import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier;
import 'package:flutter/rendering.dart' show RenderProxyBox;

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
  /// Local (offline) match. Offline tables are PATIENT: the game
  /// waits for the player for as long as the match screen is open
  /// (leaving closes the match), so no countdown is drawn on the
  /// player's own trick turn. The trump pick is the one offline
  /// window that really expires (15s auto-pick).
  final bool offline;
  final int? deadlineMs; // server epoch ms
  /// Server expiry of the open tek window for THIS seat (decide /
  /// exchange are both 10s). Null when nothing publishes one
  /// (offline), where the table latches its own anchor.
  final int? tekDeadlineMs;
  final int skewMs; // serverNow - clientNow
  final List<ChatMsg>? chat;
  final bool canResume;
  final void Function(Card) onPlay;
  final void Function(Suit) onTrump;
  final VoidCallback? onRedeal;
  final VoidCallback? onTek;
  final VoidCallback? onTekPass;
  final void Function(Card)? onExchangeGive;
  final void Function(int seat) onProfile;
  final VoidCallback onMenu;
  final void Function(String code)? onChat;
  final VoidCallback? onResume;
  final bool showChat; // online only
  // Shared 100ms clock (online passes its watchdog notifier so a
  // single timer drives both). The turn-drain overlay listens to
  // it locally instead of the whole table rebuilding 10x/second.
  final ValueListenable<int>? nowListenable;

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
    this.offline = false,
    this.deadlineMs,
    this.tekDeadlineMs,
    this.skewMs = 0,
    this.chat,
    this.canResume = false,
    required this.onPlay,
    required this.onTrump,
    this.onRedeal,
    this.onTek,
    this.onTekPass,
    this.onExchangeGive,
    required this.onProfile,
    required this.onMenu,
    this.onChat,
    this.onResume,
    this.showChat = false,
    this.nowListenable,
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
  bool _revealShown = false; // latch: reveal stays mounted once shown
  String? _revealKey;
  // Process-level reveal latch: survives this State being recreated
  // when a parent rebuild remounts the table mid-reveal (which used
  // to replay the whole ceremony from zero).
  static String? _revealFinishedKey;
  // Trump landing effects: EVERY trump played in the hand fires
  // (see didUpdateWidget); keys are '${handNo}-${card.id}'.
  int _trumpFxHand = -1;
  final Set<String> _trumpFxFired = {};
  String? _trumpFxKey;
  // Global centers of hand cards (recorded on paint) + felt anchor,
  // for rect-measured card flight into the trick.
  final Map<String, Offset> _handCenters = {};
  final GlobalKey _feltKey = GlobalKey();
  // Ids of the trick whose sweep is playing. Tied to ids instead of
  // one table-wide bool: the collect timer could fire 650ms late —
  // after the FIRST card of the next trick already landed — and that
  // brand-new card inherited the exit animation and faded away in
  // front of everyone (device report Dec 28).
  final Set<String> _collectIds = {};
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
  final ValueNotifier<int> _nowN =
      ValueNotifier<int>(DateTime.now().millisecondsSinceEpoch);
  ValueListenable<int> get _nowListenable => widget.nowListenable ?? _nowN;

  // Restart the synthesized local turn window when the acting
  // seat changes (called from initState/didUpdateWidget, never
  // from build).
  void _latchLocalTurn(PlayerView g) {
    final stage = g.tekStage;
    if (stage == null) {
      _tekKey = null;
      _tekStart = null;
    } else {
      // The exchange stage re-arms per declarer (the server resets
      // exchangeAt after every card), so the key carries the pending
      // card and not just the stage name.
      final key =
          '${g.handNo}|$stage|${g.pendingExchange?.from ?? -1}'
          '|${g.pendingExchange?.card?.id ?? ''}';
      if (key != _tekKey) {
        _tekKey = key;
        _tekStart = DateTime.now().millisecondsSinceEpoch;
      }
    }
    if (widget.deadlineMs != null) return;
    if (g.phase != Phase.play && g.phase != Phase.trump) return;
    final turnKey = g.phase == Phase.trump
        ? 't${g.handNo}'
        : '${g.handNo}-${g.trick.length}-${g.turn}-${g.tekStage}';
    if (_localTurnKey != turnKey) {
      _localTurnKey = turnKey;
      _localTurnStart = DateTime.now().millisecondsSinceEpoch;
    }
  }
  // Local turn window for the liquid drain when the server
  // sends no deadline (offline games, bot turns online).
  int? _localTurnStart;
  String? _localTurnKey;
  // Tek window anchor (10s decide / 10s exchange): online the view
  // publishes the real expiry, offline this latch is the clock.
  int? _tekStart;
  String? _tekKey;
  bool _showExchangeToast = false;
  String? _exchangeKey;
  int _pRedealSeq = -1;

  @override
  void initState() {
    super.initState();
    _revealKey = widget.matchKey;
    if (_revealFinishedKey == '${widget.matchKey}#1') {
      _revealDone = true;
      _revealShown = true;
    }
    // Trump landings already on the table at mount count as fired
    // (no shake replay on rejoin; the shake key moves only when a
    // NEW trump lands).
    final g0 = widget.game;
    _trumpFxHand = g0.handNo;
    if (g0.trump != null) {
      for (final p in g0.trick) {
        if (p.card.s == g0.trump) {
          _trumpFxFired.add('${g0.handNo}-${p.card.id}');
        }
      }
    }
    _latchLocalTurn(g0);
    // Pump the shared clock for the turn-drain overlays. When a
    // parent notifier is supplied it owns the ticking and this
    // timer stays idle (the value still flows through).
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || widget.nowListenable != null) return;
      _nowN.value = DateTime.now().millisecondsSinceEpoch;
    });
  }

  @override
  void didUpdateWidget(TableView old) {
    super.didUpdateWidget(old);
    if (widget.matchKey != _revealKey) {
      _revealKey = widget.matchKey;
      _revealDone = false;
      _revealShown = false;
      _handCenters.clear();
    }
    final g = widget.game;
    // Trump landing effects (table shake + burst): EVERY trump
    // played in the hand fires them, whoever plays it and in
    // whichever trick. The fired set updates here — before build —
    // so a trump card mounts with isTrump already true and its
    // burst/pop rides the enter animation (previously the effect
    // depended on a poll landing inside the 320ms enter window,
    // which made it fire only sometimes). The shake key moves to
    // the newest trump landing; if one poll carries several new
    // trumps, the shake fires once for the latest landing while
    // every newly-fired card still bursts.
    if (g.handNo != _trumpFxHand) {
      _trumpFxHand = g.handNo;
      _trumpFxFired.clear();
      _trumpFxKey = null;
      // Flight origins are per-hand: a stale center from a previous
      // hand would launch an opponent's same-id card from MY hand.
      _handCenters.clear();
    }
    if (g.trump != null) {
      String? newest;
      for (final p in g.trick) {
        if (p.card.s == g.trump) {
          final k = '${g.handNo}-${p.card.id}';
          if (_trumpFxFired.add(k)) {
            newest = k;
          }
        }
      }
      if (newest != null) _trumpFxKey = newest;
    }
    // trick collection + sound cues (web useEffect)
    if (g.phase == Phase.trickDone && _pPhase != Phase.trickDone) {
      // Snapshot which cards this sweep owns, at fire time.
      final ids = [for (final p in g.trick) p.card.id];
      setState(() => _collectIds.clear());
      _collectTimer?.cancel();
      _collectTimer = Timer(Duration(milliseconds: 650), () {
        if (!mounted) return;
        setState(() => _collectIds
          ..clear()
          ..addAll(ids));
        GameAudio.collect();
      });
    }
    if (g.phase != Phase.trickDone && _collectTimer != null) {
      // The trick moved on before the sweep ever fired: cancel it,
      // otherwise it lands mid-next-trick and sweeps a fresh card.
      _collectTimer?.cancel();
      _collectTimer = null;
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
    // redeal sound: a fresh thrown pile appeared
    if (g.redealDiscard != null &&
        g.redealDiscard!.isNotEmpty &&
        _pRedealSeq != g.seq) {
      _pRedealSeq = g.seq;
      if (_pSeq != -1) GameAudio.deal();
    }
    // tek-kart completion toast (3.2s pill over the felt)
    final tx = g.lastExchange;
    final txKey = tx == null
        ? null
        : '${g.handNo}-${tx.from}-${tx.to}-${tx.trumpCard?.id ?? ''}-${tx.givenCard?.id ?? ''}';
    if (txKey != null && txKey != _exchangeKey) {
      _exchangeKey = txKey;
      setState(() => _showExchangeToast = true);
      Timer(Duration(milliseconds: 3200), () {
        if (mounted && _exchangeKey == txKey) {
          setState(() => _showExchangeToast = false);
        }
      });
    }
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
      // Seed so the NEWEST existing message still bubbles on a
      // mid-match mount/remount (rejoin), instead of being
      // swallowed as history; older ones stay suppressed.
      _lastChatId = ch.isEmpty ? 0 : ch.last.id - 1;
    } else {
      final fresh = ch.where((c) => c.id > _lastChatId!).toList();
      if (fresh.isNotEmpty) {
        _lastChatId = fresh.last.id;
        // One bubble per seat: a fresh server message REPLACES
        // whatever that seat currently shows (our optimistic echo
        // or an older phrase). The pill is keyed by text in
        // _SeatView, so re-sending the SAME phrase refreshes the
        // bubble without replaying its enter animation (device
        // report: repeated taps double-fired the animation).
        final kept = _bubbles
            .where((b) => !fresh.any((c) => c.seat == b.seat))
            .toList();
        final add = <_Bubble>[];
        for (final c in fresh) {
          // Last message per seat in this batch wins.
          add.removeWhere((b) => b.seat == c.seat);
          add.add(_Bubble(c.id, c.seat, quickChatText(c.code)));
        }
        setState(() => _bubbles = [...kept, ...add]);
        final ids = add.map((a) => a.id).toSet();
        Timer(Duration(milliseconds: 3300), () {
          if (mounted) {
            setState(() =>
                _bubbles = _bubbles.where((b) => !ids.contains(b.id)).toList());
          }
        });
      }
    }
    _latchLocalTurn(g);
  }

  @override
  void dispose() {
    _collectTimer?.cancel();
    _tickTimer?.cancel();
    _nowN.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final g = widget.game;
    final you = widget.you;
    final myTeam = teamOf(you);
    // Latch once shown: startsInMs derives from per-view clock skew
    // and jitters around the 1500ms boundary on every push/poll,
    // which used to unmount/remount _HakemReveal and replay the
    // whole reveal animation. The latch keeps it mounted till onDone.
    if (!_revealShown &&
        g.hakemReveal != null &&
        g.handNo == 1 &&
        g.phase == Phase.trump &&
        widget.startsInMs > 1500) {
      _revealShown = true;
    }
    final showReveal = g.hakemReveal != null &&
        g.handNo == 1 &&
        g.phase == Phase.trump &&
        !_revealDone &&
        _revealShown;
    final myTurn = !showReveal &&
        g.phase == Phase.play &&
        g.tekStage == null &&
        g.turn == you &&
        !widget.seats[you].ai;
    final trumpPick = g.phase == Phase.trump &&
        g.hakem == you &&
        !showReveal &&
        !widget.seats[you].ai;
    final turnSeat = g.phase == Phase.trump ? g.hakem : g.turn;
    // House abilities: redeal button (trump pick, no 10 in hand)
    // and tek-kart button/prompt (single trump, not hakem).
    final showRedealBtn =
        trumpPick && widget.onRedeal != null && g.canRedeal;
    final pending = g.pendingExchange;
    final iAmExchangePartner =
        pending != null && (pending.from + 2) % 4 == you;
    final exchangePrompt = iAmExchangePartner &&
        widget.onExchangeGive != null &&
        !widget.seats[you].ai;
    final showTekBtn = widget.onTek != null &&
        widget.onTekPass != null &&
        g.phase == Phase.play &&
        g.tekStage == 'decide' &&
        g.canTek &&
        !widget.seats[you].ai &&
        !showReveal;

    // Turn-clock data for the drain overlays: the fraction is
    // computed inside each seat's overlay from the shared 100ms
    // notifier, so this build never re-runs just for the clock.
    // (Tek stages suppress the drain, as before.)
    // Tek window clock: the real server expiry online, the local
    // latch offline. The announce hold has no input to time.
    final tekDeadline = g.tekStage == 'announce'
        ? null
        : widget.tekDeadlineMs ??
            (_tekStart == null
                ? null
                : _tekStart! + kTekWindowMs.round());
    final tekWindowStart =
        widget.tekDeadlineMs != null ? null : _tekStart;
    final offlinePatientTurn = widget.offline &&
        g.tekStage == null &&
        g.phase == Phase.play &&
        turnSeat == you;
    final turnWindowStartRaw = (g.tekStage == null &&
            widget.deadlineMs == null &&
            (g.phase == Phase.play || g.phase == Phase.trump))
        ? _localTurnStart
        : null;
    final turnWindowStart =
        offlinePatientTurn ? null : turnWindowStartRaw;
    // No server deadline still means a known window: server TURN_MS
    // online, the client's own cap offline. Synthesizing the deadline
    // from the latched start gives the drain/pick bar the true span
    // (and both values together let the widgets derive it exactly),
    // instead of them assuming one length for every mode.
    final turnDeadline = offlinePatientTurn || g.tekStage != null
        ? null
        : widget.deadlineMs ??
            (turnWindowStart == null
                ? null
                : turnWindowStart! +
                    (widget.offline
                            ? kTurnWindowOfflineMs
                            : kTurnWindowOnlineMs)
                        .round());

    // Weak-phone mode (Settings > Reduce effects, or the OS
    // animator setting): shake/pulse/burst effects off, plain
    // short transitions everywhere on the table.
    final reduceFx =
        GameAudio.reduceFx || MediaQuery.of(context).disableAnimations;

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
        final tw = math.min(74.0, w * 0.19);
        // Trump badge scales continuously with the window width.
        final trumpBadge = (w * 0.115).clamp(34.0, 46.0);
        // Continuous chrome fonts/sizes (380px baseline) so every
        // bar/prompt/button shrinks smoothly in narrow windows.
        final menuF = (w * 0.046).clamp(14.0, 18.0);
        final menuW = (w * 0.113).clamp(36.0, 44.0);
        final scoreLabF = (w * 0.026).clamp(8.5, 10.0);
        final hintF = (w * 0.031).clamp(10.5, 12.0);
        final hintH = (cw * 0.55).clamp(28.0, 40.0);
        final bannerF = (w * 0.031).clamp(10.5, 12.0);
        final tekBtnF = (w * 0.033).clamp(11.0, 13.0);
        final actBtnF = (w * 0.036).clamp(12.0, 14.0);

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
                          fontSize: menuF,
                          child: Text('☰', style: TextStyle(height: 1)),
                        ),
                        // Score pill centered, trump badge overlapping
                        // its middle (pops in when trump is chosen).
                        Expanded(
                          child: Center(
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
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
                                                  fontSize: scoreLabF,
                                                  color: Color(0x99FFFFFF))),
                                          Text(faNum(g.handsWon[myTeam]),
                                              style: TextStyle(
                                                  fontSize: (w * 0.075)
                                                      .clamp(20.0, 30.0),
                                                  fontWeight: FontWeight.w900,
                                                  color: GameColors.gold,
                                                  height: 1.1)),
                                        ],
                                      ),
                                      // Gap scales CONTINUOUSLY with
                                      // the window width so the score
                                      // pill never overflows the top
                                      // bar at any size (no breakpoints).
                                      SizedBox(
                                          width:
                                              (w * 0.13).clamp(20.0, 62.0)),
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(s('them'),
                                              style: TextStyle(
                                                  fontSize: scoreLabF,
                                                  color: Color(0x99FFFFFF))),
                                          Text(faNum(g.handsWon[1 - myTeam]),
                                              style: TextStyle(
                                                  fontSize: (w * 0.075)
                                                      .clamp(20.0, 30.0),
                                                  fontWeight: FontWeight.w900,
                                                  height: 1.1)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                TweenAnimationBuilder<double>(
                                  key: ValueKey('${g.handNo}-${g.trump?.letter ?? '?'}'),
                                  tween: Tween(
                                      begin: reduceFx ? 1 : 0.5, end: 1),
                                  duration: Duration(
                                      milliseconds: reduceFx ? 1 : 300),
                                  curve: Curves.easeOutBack,
                                  builder: (_, t, child) => Transform.scale(
                                      scale: t, child: child),
                                  child: Container(
                                    width: trumpBadge,
                                    height: trumpBadge,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      boxShadow: const [
                                        BoxShadow(
                                            color: Color(0x66000000),
                                            blurRadius: 6,
                                            offset: Offset(0, 2)),
                                      ],
                                    ),
                                    child: g.trump == null
                                        ? Text(s('ui_qmark'),
                                            style: TextStyle(
                                                fontSize: trumpBadge * 0.52,
                                                fontWeight: FontWeight.w900,
                                                color: Color(0xFF111111)))
                                        : suitIcon(g.trump!, trumpBadge * 0.61),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(width: menuW),
                      ],
                    ),
                  ),
                ),

                // ---- felt ----
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: _felt(context, f1: f1, f2: f2, tw: tw,
                        turnSeat: turnSeat,
                        turnDeadline: turnDeadline,
                        turnWindowStart: turnWindowStart,
                        tekDeadline: tekDeadline,
                        tekWindowStart: tekWindowStart,
                        showReveal: showReveal,
                        trumpPick: trumpPick, reduceFx: reduceFx),
                  ),
                ),

                // ---- redeal thrown pile (public, trump phase) ----
                if (g.phase == Phase.trump &&
                    g.redealDiscard != null &&
                    g.redealDiscard!.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(12, 2, 12, 0),
                    child: _RedealPile(
                      key: ValueKey('rp-${g.handNo}-${g.seq}'),
                      cards: g.redealDiscard!.map((p) => p.card).toList(),
                      reduceFx: reduceFx,
                    ),
                  ),

                // ---- tek-kart: partner must give a card ----
                if (exchangePrompt)
                  Container(
                    margin: EdgeInsets.fromLTRB(12, 4, 12, 2),
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xE63B2412),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: GameColors.gold, width: 1.4),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(s('tek_prompt'),
                              style: TextStyle(
                                  fontSize: bannerF,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white)),
                        ),
                        const SizedBox(width: 8),
                        GameButton.gold(
                          onPressed: _selCardId == null
                              ? null
                              : () {
                                  Card? sel;
                                  for (final x in g.hand) {
                                    if (x.id == _selCardId) sel = x;
                                  }
                                  if (sel == null) return;
                                  setState(() => _selCardId = null);
                                  widget.onExchangeGive!(sel);
                                },
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 6),
                          minHeight: 0,
                          fontSize: tekBtnF,
                          child: Text(s('tek_give')),
                        ),
                      ],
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
                                fontSize: bannerF,
                                fontWeight: FontWeight.bold,
                                color: GameColors.aiGreen)),
                        if (widget.canResume && widget.onResume != null)
                          GameButton.gold(
                            onPressed: widget.onResume,
                            padding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            minHeight: 0,
                            fontSize: bannerF,
                            child: Text(s('takeBack')),
                          ),
                      ],
                    ),
                  ),

                // ---- hand fan ----
                Container(
                  constraints:
                      BoxConstraints(minHeight: cw * 1.42 + 120),
                  padding: EdgeInsets.fromLTRB(0, 4, 0, 12),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Column(
                    children: [
                      // Reserved 40px for the hint text at the top:
                      // the selected card lifts 18px into this zone
                      // and must never slide under the glyphs.
                      SizedBox(
                        height: hintH,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: pending != null && !exchangePrompt
                                ? Text(
                                    iAmExchangePartner
                                        ? s('tek_prompt')
                                        : pending.from == you
                                            ? s('tek_waiting')
                                            : s('tek_declared'),
                                    style: TextStyle(
                                        fontSize: hintF,
                                        fontWeight: FontWeight.bold,
                                        color: GameColors.gold))
                                : showRedealBtn
                                    ? Text(s('redeal_hint'),
                                        style: TextStyle(
                                            fontSize: hintF,
                                            fontWeight: FontWeight.bold,
                                            color: GameColors.gold))
                                    : myTurn
                                        ? Text(s('your_turn_tap'),
                                            style: TextStyle(
                                                fontSize: hintF,
                                                fontWeight: FontWeight.bold,
                                                color: GameColors.gold))
                                        : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: _handFan(g, cw, availW, myTurn, g.handNo, reduceFx,
                            exchangeMode: exchangePrompt,
                            faceDown: showReveal),
                      ),
                    ],
                  ),
                  // House-ability button: bottom-center, overlapping
                  // only the lower strip of the fan (card tops and
                  // pips stay readable for the decision).
                  if (showRedealBtn || showTekBtn)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 6,
                      child: Center(
                        child: showRedealBtn
                            ? GameButton.gold(
                                onPressed: () {
                                  GameAudio.click();
                                  widget.onRedeal!();
                                },
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 11),
                                minHeight: 0,
                                fontSize: actBtnF,
                                child: Text(s('redeal_btn')),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GameButton.gold(
                                    onPressed: () {
                                      GameAudio.click();
                                      widget.onTek!();
                                    },
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 20, vertical: 11),
                                    minHeight: 0,
                                    fontSize: actBtnF,
                                    child: Text(s('tek_btn')),
                                  ),
                                  SizedBox(width: 10),
                                  GameButton.ghost(
                                    onPressed: () {
                                      GameAudio.click();
                                      widget.onTekPass!();
                                    },
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 20, vertical: 11),
                                    minHeight: 0,
                                    fontSize: actBtnF,
                                    child: Text(s('tek_pass')),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    ],
                  ),
                ),
              ],
            ),

            // ---- quick chat ----
            if (widget.showChat && widget.onChat != null) ...[
              // Medal at the physical right: the bottom-left corner
              // holds our own seat avatar — the medal must never sit
              // (or hit-test) on top of it. The panel is a direct
              // child of this full-width stack (see _chatPanel).
              Positioned(
                right: 12,
                bottom: cw * 1.42 + 48,
                child: _chatButton(cw),
              ),
              if (_chatOpen)
                Positioned(
                  right: 12,
                  bottom: cw * 1.42 + 96,
                  child: _chatPanel(w),
                ),
            ],

            // ---- hand result: full-screen dim + ribbon banner ----
            if (g.phase == Phase.handDone && g.handResult != null)
              Positioned.fill(
                child: _HandDoneBanner(
                  hr: g.handResult!,
                  myTeam: myTeam,
                  reduceFx: reduceFx,
                ),
              ),

          ],
        );
      },
    );
  }

  Widget _chatButton(double cw) {
    final chatBtnF2 =
        (MediaQuery.sizeOf(context).width * 0.046).clamp(14.0, 18.0);
    return GameButton.ghost(
      onPressed: () {
        GameAudio.click();
        setState(() => _chatOpen = !_chatOpen);
      },
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      minHeight: 0,
      fontSize: chatBtnF2,
      child: Text('💬', style: TextStyle(height: 1)),
    );
  }

  // Quick-chat phrase panel. This MUST be a direct child of the
  // full-width table Stack, not nested inside the medal's own
  // medal-sized Stack: a Positioned child there is clamped to the
  // medal's width, squeezing the panel into a sliver whose phrase
  // buttons could not be tapped (device report: chat dead, taps
  // landing on the seat avatar behind it).
  Widget _chatPanel(double w) {
    return Container(
      width: math.min(224.0, w * 0.8),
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
                  // Optimistic local echo: our bubble shows
                  // instantly; the server copy (deduped in
                  // didUpdateWidget by seat+text) follows.
                  final echoId =
                      -DateTime.now().millisecondsSinceEpoch;
                  final echoText = quickChatText(q.$1);
                          setState(() => _bubbles = [
                                // One bubble per seat: our new phrase
                                // replaces our previous bubble (echo
                                // or older server copy) instead of
                                // stacking a second animation.
                                ..._bubbles
                                    .where((b) => b.seat != widget.you),
                                _Bubble(echoId, widget.you, echoText)
                              ]);
                  Timer(Duration(milliseconds: 3300), () {
                    if (mounted) {
                      setState(() => _bubbles = _bubbles
                          .where((b) => b.id != echoId)
                          .toList());
                    }
                  });
                },
                padding: EdgeInsets.symmetric(
                    horizontal: 8, vertical: 6),
                minHeight: 0,
                fontSize:
                    (MediaQuery.sizeOf(context).width * 0.031)
                        .clamp(10.5, 12.0),
                child: Text(quickChatText(q.$1),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
    );
  }

  Widget _handFan(PlayerView g, double cw, double availW, bool myTurn,
      int handNo, bool reduceFx,
      {bool exchangeMode = false, bool faceDown = false}) {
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
    final n = hand.length;
    // Spacing redistributes gently when a card leaves: the pitch
    // grows just enough that neighbours spread a little and fill
    // the gap, but never past a standard maximum — so a 5-card
    // hand stays visibly shorter than a 13-card one instead of
    // stretching edge-to-edge. The fan lives in the full-width box
    // and stays centered in it for the whole hand.
    final fitStep = n > 1 ? (availW - cw) / (n - 1) : 0.0;
    final maxStep = cw * 0.62; // standard max pitch between cards
    final step = math.min(fitStep, maxStep);
    final totalW = cw + step * (n - 1);
    final fixedW = availW;
    final startX = (fixedW - totalW) / 2;
    final mid = (n - 1) / 2;
    final selId = (myTurn || exchangeMode) ? _selCardId : null;
    // Keyed DIRECTLY under the Stack (no Builder wrapper): the
    // AnimatedPositioned keys must be direct Stack children or
    // Flutter remounts them positionally when indices shift after
    // a play, the slide animation never runs, and the fan visibly
    // jumps/re-stacks instead of settling smoothly.
    Widget fanCard(int i) {
      final c = hand[i];
      final legal = exchangeMode || legalSet.contains(c.id);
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
        duration: Duration(milliseconds: reduceFx ? 60 : 220),
        curve: Curves.easeOut,
        left: startX + i * step,
        top: dy - (selected ? 18 : (myTurn && legal ? 8 : 0)),
        child: _RectRecorder(
          id: c.id,
          sink: _handCenters,
          child: _DealIn(
          index: i,
          card: c,
          cw: cw,
          faceDown: faceDown,
          // No halo/glow of any kind in hand (neither for legal
          // cards nor trump): unplayable cards gray out, playable
          // ones stay plain. The trump effect only happens on the
          // table. Trump-pick phase stays clear.
          dim: !exchangeMode &&
              g.phase != Phase.trump &&
              (!myTurn || !legalSet.contains(c.id)),
          themeId: widget.myBack,
          reduceFx: reduceFx,
          fanAngle: ang,
          selected: selected,
          onTap: exchangeMode
              ? () {
                  GameAudio.click();
                  setState(() => _selCardId = selected ? null : c.id);
                }
              : myTurn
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
          onDragPlay: (!exchangeMode && myTurn)
              ? (legal ? play : () => GameAudio.error())
              : null,
          ),
        ),
      );
    }

    return SizedBox(
      key: ValueKey('hand-$handNo'),
      width: fixedW,
      height: cw * 1.42 + 62,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < n; i++) fanCard(i),
        ],
      ),
    );
  }

  /// Tricks taken by [team] this hand as one small stack of mini
  /// card backs (reference-game style, anchored at the table
  /// corners): each taken trick is one mini back and a newly taken
  /// trick slides UNDER the pile. The top card (first taken trick)
  /// stays fixed at the pile's anchor end and carries the count
  /// badge: tricks taken this hand (1, 2, 3...).
  ///
  /// Ours ([opponent] false): anchored at the bottom-right corner,
  /// each newer trick shifts under it toward the left by only 20%
  /// of the width, so a sliver of every layer below stays visible.
  /// Opponents (true): hanging under the left profile, the pile
  /// grows mainly DOWNWARD — newer tricks drift toward the
  /// left-down for the first few layers, then continue straight
  /// down. [maxHeight] caps the growth (short felts shrink the
  /// step instead of running into the bottom profile).
  Widget _capturedPile(PlayerView g, int team, String backId,
      {required bool opponent, double maxHeight = 1e9}) {
    final n = g.tricksWon[team];
    if (n == 0) return const SizedBox.shrink();
    const bw = 30.0;
    final bh = bw * 1.42;
    const stepX = bw * 0.20; // 20% of each lower card peeks out
    const stepY = 2.5;
    const oppMaxShift = 12.0; // left drift caps, then straight down
    final oppStepY = opponent
        ? (n > 1
            ? math.min(8.0, math.max(3.0, (maxHeight - bh) / (n - 1)))
            : 8.0)
        : 0.0;
    final maxOppShift =
        opponent ? math.min((n - 1) * 4.0, oppMaxShift) : 0.0;
    final pileW = opponent ? bw + maxOppShift : bw + (n - 1) * stepX;
    final pileH = opponent ? bh + (n - 1) * oppStepY : bh + (n - 1) * stepY;

    return SizedBox(
      width: pileW,
      height: pileH,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Deepest (newest, underneath) painted first; the first
          // taken trick stays on top at the anchor end in both
          // piles. Ours: each newer layer is one 20% step further
          // left. Opponents: each newer layer steps down, drifting
          // left only until the cap, then continuing straight down.
          for (var i = n - 1; i >= 0; i--)
            Positioned(
              left: opponent
                  ? maxOppShift - math.min(i * 4.0, oppMaxShift)
                  : (n - 1 - i) * stepX,
              top: i * (opponent ? oppStepY : stepY),
              child: CardBack(w: bw, backId: backId),
            ),
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              width: (bw * 0.42).clamp(14.0, 20.0),
              height: (bw * 0.42).clamp(14.0, 20.0),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xD9000000),
                shape: BoxShape.circle,
                border: Border.all(color: GameColors.gold, width: 1.4),
              ),
              child: Text(faNum(n),
                  style: TextStyle(
                      fontSize: (bw * 0.23).clamp(8.5, 11.0),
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
      int? turnDeadline,
      int? turnWindowStart,
      int? tekDeadline,
      int? tekWindowStart,
      required bool showReveal,
      required bool trumpPick,
      required bool reduceFx}) {
    final g = widget.game;
    final you = widget.you;
    final myTeam = teamOf(you);
    final winnerRel = g.trickWinner == null ? null : _rel(g.trickWinner!, you);
    final hasArt = widget.tableArt != null;

    // Latest trump landing this hand (tracked in
    // didUpdateWidget); every new trump landing moves it and
    // re-fires the table shake.
    final trumpShakeKey = _trumpFxKey;

    return LayoutBuilder(builder: (context, c) {
      final fw = c.maxWidth;
      final fh = c.maxHeight;
      // Opponent pile hangs under the left profile (worst-case
      // profile height 86 with its turn ring); cap its height so
      // even a 13-trick pile never reaches our bottom profile.
      final oppPileTop = fh * 0.34 + 98;
      final oppPileMaxH = math.max(48.0, (fh - 96) - oppPileTop);
      return Stack(
        key: _feltKey,
        // Bubbles/crowns overflow the felt edges by design (the top
        // seat's bubble sits above the felt) — never clip them.
        clipBehavior: Clip.none,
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
                    // Table artwork in its 9:16 extended canvas:
                    // cover fills the felt edge-to-edge (the pattern
                    // continues into every corner) while the frame
                    // keeps the same size/place as the old contain
                    // render — only pattern margins crop on tall
                    // felts, never the frame itself.
                    if (hasArt)
                      Positioned.fill(
                        // Static layer: keep its raster out of the
                        // 10fps table rebuilds (weak phones).
                        child: RepaintBoundary(
                          child: Image.asset(
                            widget.tableArt!,
                            fit: BoxFit.cover,
                            cacheWidth: (MediaQuery.sizeOf(context).width *
                                    MediaQuery.of(context).devicePixelRatio)
                                .round(),
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    if (!hasArt)
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _FeltSheenPainter(),
                            child: SizedBox.expand(),
                          ),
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
          if (g.hakemReveal != null &&
              g.handNo == 1 &&
              g.phase == Phase.trump &&
              _revealShown)
            Positioned.fill(
              key: const ValueKey('hakem-reveal-slot'),
              child: _HakemReveal(
                key: const ValueKey('hakem-reveal'),
                mv: widget,
                reduceFx: reduceFx,
                finished: _revealDone,
                onDone: () {
                  _revealFinishedKey = '${widget.matchKey}#1';
                  if (mounted) setState(() => _revealDone = true);
                },
              ),
            ),

          // seats
          for (var r = 0; r < 4; r++)
            _seatAt(r, (you + r) % 4, g, myTeam, turnSeat, fh, fw,
                turnDeadline: turnDeadline,
                turnWindowStart: turnWindowStart),

          // Captured trick piles anchored at the table corners
          // (reference pattern): opponents hang under the left
          // profile growing down; ours sits at the bottom-right
          // corner growing left in 20% steps.
          Positioned(
            left: 24,
            top: oppPileTop,
            child: RepaintBoundary(
              child: _capturedPile(g, 1 - myTeam,
                  widget.seats[(you + 2) % 4].cardBack,
                  opponent: true, maxHeight: oppPileMaxH),
            ),
          ),
          Positioned(
            right: 14,
            bottom: 14,
            child: RepaintBoundary(
              child: _capturedPile(g, myTeam,
                  widget.seats[(you + 1) % 4].cardBack,
                  opponent: false),
            ),
          ),

          // trick center (shakes subtly when a trump lands)
          Positioned(
            left: fw / 2,
            top: fh * 0.46,
            child: Transform.translate(
              offset: Offset(-tw / 2, -tw * 1.42 / 2),
              child: _TrickShake(
                trigger: trumpShakeKey,
                reduceFx: reduceFx,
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
                        // Flight origin: where this card actually sat
                        // in the hand (rect recorder), in felt coords;
                        // seat-direction fallback for unseen hands.
                        // ONLY my own plays may use a measured center:
                        // recorder entries for cards I gave away in a
                        // tek exchange are stale, and trusting them
                        // launched opponents' cards from MY side
                        // (device report Dec 28).
                        final fromC =
                            p.seat == you ? _handCenters[p.card.id] : null;
                        final fb = _feltKey.currentContext?.findRenderObject()
                            as RenderBox?;
                        final flyFrom = (fromC != null && fb != null)
                            ? fb.globalToLocal(fromC)
                            : null;
                        final slotC = Offset(fw / 2 + offX, fh * 0.46 + offY);
                        final flyDx =
                            flyFrom == null ? dx * 230 : flyFrom.dx - slotC.dx;
                        final flyDy =
                            flyFrom == null ? dy * 230 : flyFrom.dy - slotC.dy;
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
                            collecting: _collectIds.contains(p.card.id),
                            cx: cdx * 220,
                            cy: cdy * 220,
                            themeId: widget.seats[p.seat].cardBack,
                            // Burst/pulse on every trump played in the hand.
                            isTrump: _trumpFxFired.contains('${g.handNo}-${p.card.id}'),
                            flyDx: flyDx,
                            flyDy: flyDy,
                            fxKey: '${widget.matchKey}|${g.handNo}|${p.card.id}',
                            reduceFx: reduceFx,
                          ),
                        );
                      }),
                  ],
                ),
              ),
              ),
            ),
          ),

          // trump waiting pill (centered properly)
          if (g.phase == Phase.trump && !trumpPick && !showReveal)
            Positioned(
              left: 0,
              right: 0,
              top: fh * 0.44,
              child: Center(
                  child: _waitingPill(turnDeadline, turnWindowStart)),
            ),

          // Trump selection: dim + diamond picker over the FELT
          // only. The player's hand sits below the felt and must
          // stay bright so they can read their suits while
          // choosing (this overlay used to be full-screen and
          // darkened the hand too).
          if (trumpPick)
            Positioned.fill(
              child: _TrumpPickerOverlay(
                reduceFx: reduceFx,
                deadlineMs: turnDeadline,
                windowStartMs: turnWindowStart,
                skewMs: widget.skewMs,
                nowListenable: _nowListenable,
                onTrump: (suit) {
                  GameAudio.click();
                  widget.onTrump(suit);
                },
              ),
            ),

          // tek-kart completion toast
          if (_showExchangeToast && g.lastExchange != null)
            Positioned(
              left: 0,
              right: 0,
              top: fh * 0.27,
              child: Center(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_exchangeKey),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: reduceFx ? 1 : 320),
                  curve: Curves.easeOutBack,
                  builder: (_, t, child) => Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
                  ),
                  child: Container(
                    padding:
                        EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xE63B2412),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: GameColors.gold, width: 1.4),
                    ),
                    child: Text('✦ ${s('tek_done')}',
                        style: TextStyle(
                            fontSize:
                                (MediaQuery.sizeOf(context).width * 0.033)
                                    .clamp(11.0, 13.0),
                            fontWeight: FontWeight.w900,
                            color: Colors.white)),
                  ),
                ),
              ),
            ),

          // tek window center banner (public to the whole table):
          // the ask while deciding, the declarer's name once
          // declared / exchanging, the closing line at announce.
          if (g.tekStage != null)
            Positioned(
              left: 12,
              right: 12,
              top: fh * 0.36,
              child: Center(
                  child: _tekBanner(g, reduceFx,
                      clockDeadline: tekDeadline,
                      clockWindowStart: tekWindowStart)),
            ),

        ],
      );
    });
  }

  Widget _tekBanner(PlayerView g, bool reduceFx,
      {int? clockDeadline, int? clockWindowStart}) {
    final String text;
    if (g.tekStage == 'announce') {
      text = g.tekOutcome == 'declared'
          ? s('tek_banner_go')
          : s('tek_banner_none');
    } else if (g.tekStage == 'exchange' && g.pendingExchange != null) {
      text = sf('tek_announce', [widget.seats[g.pendingExchange!.from].name]);
    } else if (g.tekDeclared.isNotEmpty) {
      text = sf('tek_announce', [widget.seats[g.tekDeclared.last].name]);
    } else {
      text = s('tek_banner_ask');
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey<String>(text),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: reduceFx ? 1 : 320),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.75 + 0.25 * t, child: child),
      ),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xE63B2412),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: GameColors.gold, width: 1.6),
          boxShadow: [
            BoxShadow(
                color: Color(0x80000000),
                blurRadius: 18,
                offset: Offset(0, 4)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: (MediaQuery.sizeOf(context).width * 0.041)
                        .clamp(13.0, 16.0),
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
            // The tek windows really do expire (auto-pass, or the
            // partner auto-giving their weakest card), so they show
            // their clock too: a timer nobody can see is no timer.
            if (clockDeadline != null || clockWindowStart != null) ...[
              const SizedBox(height: 9),
              _PickCountdownBar(
                  deadlineMs: clockDeadline,
                  windowStartMs: clockWindowStart,
                  skewMs: widget.skewMs,
                  nowListenable: _nowListenable,
                  windowMs: kTekWindowMs,
                  width: (MediaQuery.sizeOf(context).width * 0.34)
                      .clamp(120.0, 170.0)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _waitingPill(int? clockDeadline, int? clockWindowStart) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Color(0x8C000000),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(sf('choosing_trump', [widget.seats[widget.game.hakem].name]),
              style: TextStyle(
                  fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                      .clamp(12.0, 14.0),
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          const SizedBox(height: 5),
          _PickCountdownBar(
            deadlineMs: clockDeadline,
            windowStartMs: clockWindowStart,
            skewMs: widget.skewMs,
            nowListenable: _nowListenable,
            width: (MediaQuery.sizeOf(context).width * 0.34)
                .clamp(120.0, 170.0),
          ),
        ],
      ),
    );
  }

  Widget _seatAt(int r, int seat, PlayerView g, int myTeam, int turnSeat,
      double fh, double fw,
      {int? turnDeadline, int? turnWindowStart}) {
    final s = widget.seats[seat];
    final active = turnSeat == seat &&
        (g.phase == Phase.play || g.phase == Phase.trump);
    final bubble = _bubbles.where((b) => b.seat == seat).toList();
    Widget seatView = _SeatView(
      info: s,
      mine: teamOf(seat) == myTeam,
      isHakem: g.hakem == seat,
      active: active,
      turnDeadlineMs: turnDeadline,
      turnSkewMs: widget.skewMs,
      turnWindowStartMs: turnWindowStart,
      nowListenable: _nowListenable,
      // Avatar scales continuously with the felt width so seats
      // never crowd the trick area in narrow windows.
      size: (fw * 0.14).clamp(34.0, 46.0),
      bubble: bubble.isEmpty ? null : bubble.first.text,
      bubbleId: bubble.isEmpty ? null : bubble.first.id,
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
  // Turn clock for the drain overlay (server deadline or the
  // synthesized local window). The fraction is derived locally
  // from the shared 100ms notifier so seat rebuilds stay rare.
  final int? turnDeadlineMs;
  final int turnSkewMs;
  final int? turnWindowStartMs;
  final ValueListenable<int>? nowListenable;
  final double size;
  final String? bubble;
  final int? bubbleId;
  final VoidCallback onTap;

  const _SeatView({
    required this.info,
    required this.mine,
    required this.isHakem,
    required this.active,
    this.turnDeadlineMs,
    this.turnSkewMs = 0,
    this.turnWindowStartMs,
    this.nowListenable,
    required this.size,
    this.bubble,
    this.bubbleId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    Widget avatarBtn = GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AvatarWidget(
            avatar: info.avatar,
            frame: info.frame,
            size: size,
            // Turn timer as a draining layer over the portrait
            // only (its top edge sinks downward as the deadline
            // approaches); the frame paints over it and the
            // profile box does not grow.
            overlay: active
                ? _TurnDrainClock(
                    deadlineMs: turnDeadlineMs,
                    skewMs: turnSkewMs,
                    windowStartMs: turnWindowStartMs,
                    nowListenable: nowListenable,
                    size: size)
                : null,
          ),
        ],
      ),
    );
    return SizedBox(
      width: size * 1.83,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              avatarBtn,
              if (bubble != null)
                // Wide centered band (wider than the avatar): the
                // pill sizes to its text and stays centered on the
                // avatar's center line, above the profile. Keyed by
                // text so a same-phrase refresh doesn't replay the
                // enter animation.
                PositionedDirectional(
                  top: -size * 0.78,
                  start: -size * 1.3,
                  end: -size * 1.3,
                  child: Center(
                        child: _BubblePill(
                            key: ValueKey(bubble), text: bubble!)),
                ),
              if (isHakem)
                PositionedDirectional(
                  top: -6,
                  end: -6,
                  child: _CrownBadge(size * 0.52),
                ),
              if (info.ai)
                PositionedDirectional(
                  bottom: -6,
                  start: 0,
                  end: 0,
                  child: Center(
                    child: SizedBox(
                      width: size * 0.57,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: GameColors.aiBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Color(0x995FBF8F)),
                        ),
                        child: Text('AI',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: (size * 0.22).clamp(8.0, 10.0),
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
            constraints: BoxConstraints(maxWidth: size * 1.83),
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
                    fontSize: (size * 0.26).clamp(9.5, 12.0),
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
  final double size;
  const _CrownBadge([this.size = 24]);

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: GameColors.gold,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      child: Text('👑', style: TextStyle(fontSize: size * 0.54, height: 1)),
    );
  }
}

class _BubblePill extends StatelessWidget {
  final String text;
  const _BubblePill({super.key, required this.text});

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
        constraints: const BoxConstraints(maxWidth: 300),
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        // Single line: the pill grows with its text (up to the
        // centered band in _SeatView) instead of wrapping narrow.
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: (MediaQuery.sizeOf(context).width * 0.031)
                    .clamp(10.5, 12.0),
                fontWeight: FontWeight.bold,
                color: Color(0xFF1B2B22))),
      ),
    );
  }
}

/// Turn-timer drain layer: a translucent wash anchored to the
/// BOTTOM of the portrait circle whose top edge sinks as the
/// deadline approaches (full at turn start, gone at zero).
/// Clipped to the avatar only (see AvatarWidget.overlay) —
/// never over the frame, and the profile box does not grow.
/// The surface is drawn as a slow liquid wave.
/// Computes the drain fraction from the shared clock notifier
/// and rebuilds ONLY the drain overlay on each tick (the table
/// itself rebuilds only on server views).
class _TurnDrainClock extends StatelessWidget {
  final int? deadlineMs;
  final int skewMs;
  final int? windowStartMs;
  final ValueListenable<int>? nowListenable;
  final double size;

  const _TurnDrainClock({
    this.deadlineMs,
    this.skewMs = 0,
    this.windowStartMs,
    this.nowListenable,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final listenable = nowListenable;
    if (deadlineMs == null && windowStartMs == null) {
      return const SizedBox.shrink();
    }
    if (listenable == null) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: listenable,
      builder: (_, nowMs, __) {
        final span = _turnSpanMs(deadlineMs, windowStartMs);
        final double frac;
        if (deadlineMs != null) {
          frac = (deadlineMs! - (nowMs + skewMs)) / span;
        } else {
          frac = (windowStartMs! + span - nowMs) / span;
        }
        return _TurnDrain(frac: frac.clamp(0.0, 1.0), size: size);
      },
    );
  }
}

/// Turn-window lengths for the drain ring and the pick countdown:
/// online the server moves for you at TURN_MS=20s
/// (src/server/match.ts), offline the client's own auto-move cap is
/// 15s (screens/match_screen.dart _tick). Keeping them explicit
/// stops the bars from emptying before the clock actually fires.
/// Tek windows: TEK_DECIDE_MS / TEK_EXCHANGE_MS online, and the same
/// 10s caps in the offline tick.
const double kTekWindowMs = 10000;
const double kTurnWindowOnlineMs = 20000;
const double kTurnWindowOfflineMs = 15000;

/// Length of the window the clocks are measuring. When the table
/// knows both ends of the window it divides by the real span; with
/// only a deadline it is a server-capped window (20s), and with only
/// a local latch it is the offline cap (15s).
double _turnSpanMs(int? deadlineMs, int? windowStartMs) {
  if (deadlineMs != null && windowStartMs != null) {
    final d = (deadlineMs - windowStartMs).toDouble();
    if (d >= 1000) return d;
  }
  return deadlineMs != null ? kTurnWindowOnlineMs : kTurnWindowOfflineMs;
}

/// Countdown bar for the trump-pick window (hakem's picker and
/// the waiting pill): same clock source as the avatar drain
/// (server deadline online, local latch offline), drawn where
/// the eyes already are during the pick. Gold while time
/// remains, red in the last quarter.
class _PickCountdownBar extends StatelessWidget {
  final int? deadlineMs;
  final int? windowStartMs;
  final int skewMs;
  final ValueListenable<int>? nowListenable;
  final double width;
  /// Explicit window length (tek bars: 10s). Null = derive it from
  /// the two clock ends / the mode defaults.
  final double? windowMs;

  const _PickCountdownBar(
      {super.key,
      this.deadlineMs,
      this.windowStartMs,
      this.skewMs = 0,
      this.nowListenable,
      this.windowMs,
      required this.width});

  @override
  Widget build(BuildContext context) {
    final listenable = nowListenable;
    if (listenable == null ||
        (deadlineMs == null && windowStartMs == null)) {
      return const SizedBox.shrink();
    }
    final barH =
        (MediaQuery.sizeOf(context).width * 0.015).clamp(4.0, 6.0);
    return SizedBox(
      width: width,
      height: barH,
      child: ValueListenableBuilder<int>(
        valueListenable: listenable,
        builder: (_, nowMs, __) {
          final span =
              windowMs ?? _turnSpanMs(deadlineMs, windowStartMs);
          final double frac;
          if (deadlineMs != null) {
            frac = (deadlineMs! - (nowMs + skewMs)) / span;
          } else {
            frac = (windowStartMs! + span - nowMs) / span;
          }
          final f = frac.clamp(0.0, 1.0);
          return ClipRRect(
            borderRadius: BorderRadius.circular(barH),
            child: Stack(
              children: [
                const Positioned.fill(
                    child: ColoredBox(color: Color(0x33FFFFFF))),
                FractionallySizedBox(
                  widthFactor: f,
                  alignment: AlignmentDirectional.centerStart,
                  child: ColoredBox(
                      color: f < 0.25
                          ? const Color(0xFFF87171)
                          : const Color(0xFFE8C767)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TurnDrain extends StatefulWidget {
  final double frac; // remaining 1 -> 0
  final double size;

  const _TurnDrain({required this.frac, required this.size});

  @override
  State<_TurnDrain> createState() => _TurnDrainState();
}

class _TurnDrainState extends State<_TurnDrain>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (!GameAudio.reduceFx &&
        !MediaQuery.of(context).disableAnimations) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.frac.clamp(0.0, 1.0);
    if (f <= 0) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _wave,
      builder: (_, __) => CustomPaint(
        size: Size(widget.size, widget.size),
        painter: _TurnLiquidPainter(f, _wave.value, f < 0.33),
      ),
    );
  }
}

/// Liquid surface for [_TurnDrain]: sine-wave top edge with a
/// gradient fill (bright at the surface, fading downward) and
/// a bright surface stroke that follows the wave.
class _TurnLiquidPainter extends CustomPainter {
  final double frac;
  final double phase; // 0..1 loop
  final bool danger;

  const _TurnLiquidPainter(this.frac, this.phase, this.danger);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final levelY = h * (1 - frac);
    const amp = 3.0;
    final pts = <Offset>[];
    for (double x = 0; x <= w; x += 2) {
      final y = levelY +
          math.sin(x / w * math.pi * 3 + phase * math.pi * 2) * amp;
      pts.add(Offset(x, y));
    }
    final fill = Path()..moveTo(0, h);
    for (final p in pts) {
      fill.lineTo(p.dx, p.dy);
    }
    fill
      ..lineTo(w, h)
      ..close();
    final grad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: danger
          ? const [Color(0x66FF6B5E), Color(0x33000000)]
          : const [Color(0x66E8C767), Color(0x33000000)],
    ).createShader(Rect.fromLTWH(0, levelY - amp, w, h - levelY + amp));
    canvas.drawPath(fill, Paint()..shader = grad);
    final surf = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts) {
      surf.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      surf,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color =
            danger ? const Color(0xFFFF6B5E) : const Color(0xFFE8C767),
    );
  }

  @override
  bool shouldRepaint(covariant _TurnLiquidPainter old) =>
      old.frac != frac || old.phase != phase || old.danger != danger;
}

class _TrumpBurstPainter extends CustomPainter {
  final double t; // enter progress 0..1
  const _TrumpBurstPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - t).clamp(0.0, 1.0);
    if (fade <= 0) return;
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = math.max(size.width, size.height) * 0.62;
    // soft gold glow blooming at the landing point
    final glow = Paint()
      ..color = Color(0xFFE8C767).withAlpha((64 * fade).round());
    canvas.drawCircle(c, maxR * (0.35 + 0.3 * t), glow);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 + 3 * fade
      ..color = Color(0xFFE8C767).withAlpha((190 * fade).round());
    canvas.drawCircle(c, maxR * (0.45 + 0.55 * t), ring);
    // delayed echo ring trailing the main one
    final t2 = ((t - 0.3) / 0.7).clamp(0.0, 1.0);
    if (t2 > 0) {
      final fade2 = 1 - t2;
      final ring2 = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + 2 * fade2
        ..color = Color(0xFFFFD98A).withAlpha((140 * fade2).round());
      canvas.drawCircle(c, maxR * (0.3 + 0.55 * t2), ring2);
    }
    final ray = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = Color(0xFFFFD98A).withAlpha((170 * fade).round());
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4 + t * 0.6;
      // deterministic per-ray length variance (no salt shaker look)
      final jitter = 0.82 + 0.3 * (0.5 + 0.5 * math.sin(i * 2.39));
      final r1 = maxR * (0.55 + 0.35 * t) * jitter;
      final r2 = r1 + maxR * 0.14 * fade * jitter;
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

/// Subtle decaying shake of the whole trick area when a trump
/// card lands ([trigger] changes identity for every new trump).
class _TrickShake extends StatefulWidget {
  final String? trigger;
  final bool reduceFx;
  final Widget child;

  const _TrickShake({
    super.key,
    required this.trigger,
    required this.reduceFx,
    required this.child,
  });

  @override
  State<_TrickShake> createState() => _TrickShakeState();
}

class _TrickShakeState extends State<_TrickShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420));

  // No initState fire: the shake must replay ONLY when the trigger
  // actually changes. Firing on mount replayed it whenever this
  // element was remounted with a stale trigger — half of the
  // "trump animation plays twice" bug.
  @override
  void didUpdateWidget(_TrickShake old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger &&
        widget.trigger != null &&
        !widget.reduceFx) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = _c.value;
        if (t <= 0 || t >= 1 || widget.reduceFx) return child ?? widget.child;
        final dx = math.sin(t * math.pi * 3) * (1 - t) * 5.0;
        final dy = math.sin(t * math.pi * 2 + 0.8) * (1 - t) * 2.6;
        return Transform.translate(
            offset: Offset(dx, dy), child: child ?? widget.child);
      },
      child: widget.child,
    );
  }
}

/// Records the global center of its child (keyed by [id]) on every
/// paint, so a card landing in the trick can fly from where it
/// actually sat in the hand — rect-measured flight. (Independent
/// implementation of the generic technique used by vemore/zapzap's
/// felt animations; that project is GPL-3, no code was taken.)
class _RectRecorder extends SingleChildRenderObjectWidget {
  final String id;
  final Map<String, Offset> sink;

  const _RectRecorder(
      {super.key, required this.id, required this.sink, required Widget child})
      : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRectRecorder(id, sink);

  @override
  void updateRenderObject(BuildContext context, _RenderRectRecorder ro) {
    ro.id = id;
    ro.sink = sink;
  }
}

class _RenderRectRecorder extends RenderProxyBox {
  _RenderRectRecorder(this.id, this.sink);

  String id;
  Map<String, Offset> sink;

  @override
  void paint(PaintingContext context, Offset offset) {
    sink[id] = localToGlobal(Offset(size.width / 2, size.height / 2));
    super.paint(context, offset);
  }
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
  final bool reduceFx;
  // Flight start offset (slot-relative), measured from the hand.
  final double flyDx;
  final double flyDy;
  // Stable landing identity (match|hand|card) for the process-level
  // already-landed guard in _TrickCardState.
  final String fxKey;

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
    required this.reduceFx,
    this.isTrump = false,
    this.flyDx = 0,
    this.flyDy = 0,
    this.fxKey = '',
  });

  @override
  State<_TrickCard> createState() => _TrickCardState();
}

class _TrickCardState extends State<_TrickCard>
    with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
      vsync: this,
      // Reduced-FX still flies (280ms): the flight is core play
      // readability, not decoration; at 140ms it read as a
      // teleport on device.
      duration: Duration(milliseconds: widget.reduceFx ? 280 : 480));
  late final AnimationController _collect = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.reduceFx ? 200 : 500));

  // Process-level landed registry: a settled card's enter must
  // never replay, whatever remounts it (parent rebuilds at trump
  // landings used to restart siblings' landing animations).
  static final Set<String> _landedFx = {};

  @override
  void initState() {
    super.initState();
    final key = widget.fxKey;
    if (key.isNotEmpty && _landedFx.contains(key)) {
      _enter.value = 1;
      return;
    }
    if (key.isNotEmpty) {
      if (_landedFx.length > 4096) _landedFx.clear();
      _landedFx.add(key);
    }
    // First mount of this key in this process = a fresh landing:
    // ALWAYS fly in from the hand (device report: played cards
    // teleported straight to the table; the old trump/fresh gate
    // suppressed the flight whenever its timing missed the
    // landing frame). Remounts of settled cards are caught by
    // the landed registry above and start at rest, so settled
    // cards and their trump bursts never replay.
    _enter.forward();
  }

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
        final fx = widget.reduceFx ? 0.25 : 1.0;
        // Arced flight from the measured hand position, with a
        // small parabolic lift and a landing settle.
        final mt = Curves.easeOutCubic.transform(_enter.value);
        final fromX = widget.flyDx * (1 - mt);
        final fromY =
            widget.flyDy * (1 - mt) - math.sin(mt * math.pi) * 34 * fx;
        final settle =
            math.sin(math.min(_enter.value * 1.3, 1.0) * math.pi);
        final scaleVal = 0.8 +
            0.2 * e +
            0.05 * settle * (widget.isTrump ? 1.5 : 1.0);
        final pop = widget.isTrump && !widget.reduceFx
            ? 0.20 * math.sin(e * math.pi)
            : 0.0;
        final rotDeg = widget.rot + widget.rot * 2 * (1 - e) * fx;
        // Trump landing shake: quick decaying rotational
        // wobble of the card itself as the burst fires.
        final wobble = widget.isTrump && !widget.reduceFx
            ? math.sin(e * math.pi * 4) * (1 - e) * 4.0
            : 0.0;
        final opacity = 0.2 + 0.8 * e;
        final cx = widget.cx * c;
        final cy = widget.cy * c;
        final cScale = 1 - 0.5 * c;
        final cRot = 25.0 * c * fx;
        final cOpacity = 1 - c;
        final core = Opacity(
          opacity: (opacity * cOpacity).clamp(0, 1),
          child: Transform.translate(
            offset: Offset(fromX + cx, fromY + cy),
            child: Transform.rotate(
              angle: (rotDeg + cRot + wobble) * math.pi / 180,
              child: Transform.scale(
                scale: (scaleVal + pop) * cScale,
                child: child,
              ),
            ),
          ),
        );
        // Soft contact shadow: tightens and darkens as the card
        // settles onto the felt.
        final shadow = Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: Transform.translate(
                offset: Offset(0, 12 * (1 - mt) + 2),
                child: Container(
                  width: widget.w * (0.7 + 0.22 * mt),
                  height: widget.w * 1.42 * (0.7 + 0.22 * mt) * 0.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withAlpha(
                        ((0.10 + 0.12 * (1 - mt)) * (1 - c) * 255).round()),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(
                            ((0.30 * (1 - mt) + 0.12) * (1 - c) * 255).round()),
                        blurRadius: 16 * (1 - mt) + 7,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        // Trump on the table: landing burst ring/rays only
        // (the old pulsing rectangle frame was removed — it
        // read as an ugly box around the card).
        return Stack(
          clipBehavior: Clip.none,
          children: [
            shadow,
            core,
            if (widget.isTrump && !widget.reduceFx)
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
      child: RepaintBoundary(
          child: CardFace(card: widget.card, w: widget.w, themeId: widget.themeId, isTrump: widget.isTrump)),
    );
  }
}

/// Hand card with dealIn entrance (web: .45s, stagger 45ms, from -260px).
/// Hand cards render plain: no legal glow, no trump halo — the
/// trump effect only plays on the table (see _TrickCard).
class _DealIn extends StatefulWidget {
  final int index;
  final Card card;
  final double cw;
  final bool dim;
  final VoidCallback? onTap;
  final String? themeId;
  final bool reduceFx;
  final double fanAngle;
  final bool selected;
  // Face-down while the hakem-determination ceremony is still on
  // screen: in a real coffeehouse the determination cards are
  // flipped from the deck BEFORE anybody looks at a hand, so the
  // fan must not be readable until that ceremony ends.
  final bool faceDown;
  final VoidCallback? onDragPlay;

  const _DealIn({
    required this.index,
    required this.card,
    required this.cw,
    required this.dim,
    required this.onTap,
    required this.reduceFx,
    this.themeId,
    this.fanAngle = 0,
    this.selected = false,
    this.faceDown = false,
    this.onDragPlay,
  });

  @override
  State<_DealIn> createState() => _DealInState();
}

class _DealInState extends State<_DealIn> {
  // Grab-and-carry drag: the card follows the finger; releasing it
  // dragged UP (or flicked up fast) plays it, releasing anywhere
  // else animates it back home. Tap (select, tap-again-to-play) is
  // untouched — the pan recognizer only takes over once the finger
  // moves past touch slop. (The old Draggable checked
  // DraggableDetails.offset.dy, an absolute screen Y that never
  // goes negative for a bottom-of-screen hand — drags never
  // played.)
  Offset _drag = Offset.zero;
  bool _dragging = false;

  void _endDrag({required bool play}) {
    if (!mounted) return;
    setState(() {
      _dragging = false;
      if (!play) _drag = Offset.zero; // animate back home
    });
    if (play) widget.onDragPlay?.call();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final card = widget.card;
    final cw = widget.cw;
    final enabled = widget.onTap != null;
    final lifted = widget.selected || _dragging;
    final child = AnimatedContainer(
      duration:
          Duration(milliseconds: _dragging || widget.reduceFx ? 0 : 160),
      curve: Curves.easeOut,
      transform: Matrix4.translationValues(_drag.dx, _drag.dy, 0),
      child: GestureDetector(
        onTap: widget.onTap,
        onPanStart:
            enabled ? (_) => setState(() => _dragging = true) : null,
        onPanUpdate: enabled
            ? (d) => setState(() => _drag += d.delta)
            : null,
        onPanEnd: enabled
            ? (d) {
                final up = _drag.dy < -70 ||
                    d.velocity.pixelsPerSecond.dy < -500;
                _endDrag(play: up);
              }
            : null,
        onPanCancel: enabled ? () => _endDrag(play: false) : null,
        child: AnimatedRotation(
          duration: Duration(milliseconds: widget.reduceFx ? 60 : 180),
          turns: widget.fanAngle / (2 * 3.14159),
          child: Transform.scale(
            scale: lifted ? 1.06 : 1.0,
            child: RepaintBoundary(
              child: AnimatedSwitcher(
                duration: Duration(
                    milliseconds: widget.reduceFx ? 90 : 260),
                switchInCurve: Curves.easeOut,
                child: widget.faceDown
                    ? CardBack(
                        key: const ValueKey('back'),
                        w: cw,
                        backId: widget.themeId ?? 'cb_classic')
                    : CardFace(
                        key: const ValueKey('face'),
                        card: card,
                        w: cw,
                        dim: widget.dim,
                        themeId: widget.themeId),
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.reduceFx) return child;
    final delay = Duration(milliseconds: math.min(widget.index, 12) * 45);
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
            offset: Offset(
                (6 - widget.index) * 12 * (1 - e), -260 * (1 - e)),
            child: Transform.scale(scale: 0.4 + 0.6 * e, child: child),
          ),
        );
      },
      child: child,
    );
  }
}

/// Public pile of the hakem's thrown five cards (redeal ability):
/// small face-up row with a caption on the table edge above the
/// hand fan, so every seat sees exactly what was thrown away.
class _RedealPile extends StatelessWidget {
  final List<Card> cards;
  final bool reduceFx;
  const _RedealPile(
      {super.key, required this.cards, required this.reduceFx});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    const rots = [-0.10, -0.04, 0.0, 0.04, 0.10];
    final row = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xB3000000),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(s('redeal_thrown'),
              style: TextStyle(
                  fontSize: (MediaQuery.sizeOf(context).width * 0.026)
                      .clamp(9.0, 10.0),
                  fontWeight: FontWeight.bold,
                  color: GameColors.gold)),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < cards.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Transform.rotate(
                  angle: rots[i % rots.length],
                  child: CardFace(card: cards[i], w: 40),
                ),
              ),
          ],
        ),
      ],
    );
    if (reduceFx) return row;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
            offset: Offset(0, -10 * (1 - t)), child: child),
      ),
      child: row,
    );
  }
}

/// Trump selection overlay (reference pattern): the whole table
/// dims and four large diamond tiles sit in the empty center —
/// diamonds top, spades left, clubs right, hearts bottom — with
/// the prompt title above them, clear of every profile and card.
class _TrumpPickerOverlay extends StatelessWidget {
  final bool reduceFx;
  final void Function(Suit) onTrump;
  // Pick-window clock (server deadline online, local latch
  // offline) driving the countdown bar under the diamonds.
  final int? deadlineMs;
  final int? windowStartMs;
  final int skewMs;
  final ValueListenable<int>? nowListenable;

  const _TrumpPickerOverlay(
      {super.key,
      required this.reduceFx,
      required this.onTrump,
      this.deadlineMs,
      this.windowStartMs,
      this.skewMs = 0,
      this.nowListenable});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Shrink the diamond cluster on short screens so it never
    // reaches the hand fan below.
    final box = math.min(
        252.0,
        math.min(MediaQuery.of(context).size.height * 0.38,
            MediaQuery.of(context).size.width * 0.82));
    final tile = box * (88.0 / 252.0);
    final o = (box - tile) / 2;
    Widget at(Suit suit, int i,
        {double? left, double? right, double? top, double? bottom}) {
      return Positioned(
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        child: _TrumpTile(
            suit: suit,
            size: tile,
            reduceFx: reduceFx,
            index: i,
            onTap: () => onTrump(suit)),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: const ColoredBox(color: Color(0x73000000)),
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s('chooseTrump'),
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(context).width * 0.062)
                          .clamp(19.0, 24.0),
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                            color: Color(0xAA000000),
                            blurRadius: 10,
                            offset: Offset(0, 2)),
                      ])),
              const SizedBox(height: 26),
              SizedBox(
                width: box,
                height: box,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    at(Suit.d, 0, left: o, top: 0),
                    at(Suit.s, 1, left: 0, top: o),
                    at(Suit.c, 2, right: 0, top: o),
                    at(Suit.h, 3, left: o, bottom: 0),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _PickCountdownBar(
                deadlineMs: deadlineMs,
                windowStartMs: windowStartMs,
                skewMs: skewMs,
                nowListenable: nowListenable,
                width: box,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One diamond trump tile: rotated square, counter-rotated suit.
class _TrumpTile extends StatelessWidget {
  final Suit suit;
  final double size;
  final bool reduceFx;
  final int index;
  final VoidCallback onTap;

  const _TrumpTile({
    required this.suit,
    required this.size,
    required this.reduceFx,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final tile = GestureDetector(
      onTap: onTap,
      child: Transform.rotate(
        angle: math.pi / 4,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.18),
            // Cream tile so the suit pip (natural red/black)
            // stays readable — the old dark tiles made the
            // pips vanish (dark on dark).
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF7ECD2), Color(0xFFE9D29B)],
            ),
            border: Border.all(color: const Color(0xFF8A6D2F), width: 2),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 10,
                  offset: Offset(0, 4)),
            ],
          ),
          child: Transform.rotate(
            angle: -math.pi / 4,
            child: Center(child: suitIcon(suit, size * 0.48)),
          ),
        ),
      ),
    );
    if (reduceFx) return tile;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 300 + index * 80),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0).toDouble(),
        child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
      ),
      child: tile,
    );
  }
}

/// Hand result banner (reference pattern): full dim + a wide
/// animated ribbon across the upper table announcing the winner
/// and the score line — no text sits under any card or profile.
class _HandDoneBanner extends StatefulWidget {
  final HandResult hr;
  final int myTeam;
  final bool reduceFx;

  const _HandDoneBanner(
      {super.key,
      required this.hr,
      required this.myTeam,
      required this.reduceFx});

  @override
  State<_HandDoneBanner> createState() => _HandDoneBannerState();
}

class _HandDoneBannerState extends State<_HandDoneBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _confetti = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    if (widget.hr.winnerTeam == widget.myTeam && !widget.reduceFx) {
      _confetti.forward();
    }
  }

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  Widget _sticker(bool won) {
    final stkS = (MediaQuery.sizeOf(context).width * 0.118)
        .clamp(34.0, 46.0);
    return Container(
      width: stkS,
      height: stkS,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFF3D27A),
        shape: BoxShape.circle,
        border: Border.all(color: GameColors.gold, width: 2),
        boxShadow: const [
          BoxShadow(
              color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Text(won ? '🏆' : '💪',
          style: TextStyle(fontSize: stkS * 0.5)),
    );
  }

  Widget _ornament(bool won, {double size = 20}) {
    return Transform.rotate(
      angle: math.pi / 4,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: won ? const Color(0xFF8FD07E) : const Color(0xFFD07E7E),
          border: Border.all(color: GameColors.gold, width: 2),
          borderRadius: BorderRadius.circular(5),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final won = widget.hr.winnerTeam == widget.myTeam;
    final a = widget.hr.tricks[widget.hr.winnerTeam];
    final b = widget.hr.tricks[1 - widget.hr.winnerTeam];
    final details =
        '${sf(won ? 'hand_detail_won' : 'hand_detail_lost', [faNum(widget.hr.handNo), faNum(a), faNum(b)])}'
        ' • ${widget.hr.hakemTeamWon ? s('hakemStays') : s('hakemPasses')}';
    // Ribbon sizes scale continuously with the window width.
    final rw = MediaQuery.sizeOf(context).width;
    final ribbon = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Container(
          width: rw * 0.9,
          padding: EdgeInsets.symmetric(
              horizontal: (rw * 0.06).clamp(14.0, 24.0),
              vertical: (rw * 0.04).clamp(10.0, 16.0)),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: won
                  ? const [Color(0xFF8FD07E), Color(0xFF4E9A44)]
                  : const [Color(0xFFD07E7E), Color(0xFF9A4444)],
            ),
            border: Border.all(color: GameColors.gold, width: 2),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 18,
                  offset: Offset(0, 6)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(won ? s('hand_won_us') : s('hand_lost_us'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: (rw * 0.062).clamp(17.0, 25.0),
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                            color: Color(0x66000000),
                            blurRadius: 6,
                            offset: Offset(0, 2)),
                      ])),
              const SizedBox(height: 6),
              Text(details,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: (rw * 0.032).clamp(10.5, 13.0),
                      color: Colors.white.withAlpha(221))),
              if (widget.hr.kot > 0) ...[
                const SizedBox(height: 5),
                Text(
                    sf(widget.hr.kot >= 3
                        ? 'kot_hakem_banner'
                        : 'kot_banner', [faNum(widget.hr.kot)]),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: (rw * 0.037).clamp(12.0, 15.0),
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFFFE9A8),
                        shadows: [
                          Shadow(
                              color: Color(0x66000000),
                              blurRadius: 6,
                              offset: Offset(0, 2)),
                        ])),
              ],
            ],
          ),
        ),
        PositionedDirectional(
            start: -12,
            child: _ornament(won, size: (rw * 0.05).clamp(14.0, 20.0))),
        PositionedDirectional(
            end: -12,
            child: _ornament(won, size: (rw * 0.05).clamp(14.0, 20.0))),
        PositionedDirectional(
            top: -10,
            start: 0,
            end: 0,
            child: Center(
                child: _ornament(won,
                    size: (rw * 0.041).clamp(12.0, 16.0)))),
        PositionedDirectional(top: -16, end: 18, child: _sticker(won)),
      ],
    );
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: Color(0x73000000))),
        if (won && !widget.reduceFx)
          Positioned.fill(
              child: IgnorePointer(child: _ConfettiBurst(_confetti))),
        Align(
          alignment: const Alignment(0, -0.38),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: widget.reduceFx ? 150 : 550),
            curve: Curves.easeOutBack,
            builder: (_, t, child) {
              if (widget.reduceFx) return Opacity(opacity: t, child: child);
              return Transform.translate(
                offset: Offset(0, -26 * (1 - t)),
                child: Transform.scale(
                    scale: 0.92 + 0.08 * t, child: child),
              );
            },
            child: ribbon,
          ),
        ),
      ],
    );
  }
}

/// Hand-win confetti burst: deterministic paper pieces raining
/// over the banner (result-screen style, shorter burst).
class _ConfettiBurst extends StatelessWidget {
  final AnimationController ctrl;
  const _ConfettiBurst(this.ctrl);

  static const _colors = [
    Color(0xFFF3D27A), // gold
    Color(0xFF8FD07E), // green
    Color(0xFFFFFFFF),
    Color(0xFFF0A35E), // orange
    Color(0xFF7EC8E3), // blue
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, __) {
        final t = ctrl.value;
        return LayoutBuilder(
          builder: (_, c) {
            final w = c.maxWidth, h = c.maxHeight;
            return Stack(
              children: [
                for (var i = 0; i < 22; i++) _piece(i, t, w, h),
              ],
            );
          },
        );
      },
    );
  }

  Widget _piece(int i, double t, double w, double h) {
    final seed = ((i * 2654435761) % 1000) / 1000.0;
    final delay = (i % 5) * 0.07;
    final p = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
    if (p <= 0 || p >= 1) return const SizedBox.shrink();
    final x = ((seed * 1.13) % 1.0) * w;
    final y = -16 + p * (h * 0.55);
    final rot = (seed * 6.28 + p * 5.0) % 6.283;
    final fade = p > 0.7 ? 1 - (p - 0.7) / 0.3 : 1.0;
    final pw = 5.0 + (i % 3) * 2.0;
    return Positioned(
      left: x,
      top: y,
      child: Opacity(
        opacity: fade.clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: rot,
          child: Container(
            width: pw,
            height: pw * 1.6,
            decoration: BoxDecoration(
              color: _colors[i % _colors.length],
              borderRadius: BorderRadius.circular(1.5),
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
  final bool reduceFx;
  final VoidCallback onDone;
  // True once the ceremony has played: renders nothing and never
  // animates/sounds again, even if this State is recreated.
  final bool finished;

  const _HakemReveal(
      {super.key,
      required this.mv,
      required this.reduceFx,
      required this.onDone,
      required this.finished});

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
    if (widget.finished) return;
    GameAudio.deal();
    final len = _reveal.length;
    _timer = Timer.periodic(Duration(milliseconds: 150), (_) {
      if (!mounted) return;
      setState(() {
        if (_idx + 1 >= len) {
          _timer?.cancel();
          _idx = len;
          GameAudio.trump();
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
    if (widget.finished) return const SizedBox.shrink();
    final mv = widget.mv;
    final g = mv.game;
    final done = _idx >= _reveal.length;
    final hk = mv.seats[g.hakem];
    final shown = _reveal.take(_idx).toList();
    // Reveal cards scale down on short felts (tiny freeform
    // windows) so the four groups don't collide.
    final cw = math.min(
        46.0, math.max(38.0, MediaQuery.of(context).size.height * 0.075));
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
                  key: ValueKey(last6[i].card.id),
                  tween: Tween(begin: 0, end: 1),
                  duration:
                      Duration(milliseconds: widget.reduceFx ? 80 : 220),
                  curve: Curves.easeOut,
                  builder: (_, t, child) => Opacity(
                    opacity: t.clamp(0, 1),
                    child: Transform.translate(
                        offset: Offset(
                            0,
                            -60 *
                                (1 - t) *
                                (widget.reduceFx ? 0.2 : 1.0)),
                        child: child),
                  ),
                  // Determination cards are PUBLIC (real-Hokm
                  // rules): dealt face-up one by one until an
                  // Ace appears, then gathered back and the deck
                  // reshuffled for the real deal. So EVERY seat
                  // shows face-up here; the winning Ace gets
                  // the highlight when the sequence finishes.
                  child: CardFace(
                    card: last6[i].card,
                    w: cw,
                    themeId: widget.mv.seats[seat].cardBack,
                    legal: done &&
                        last6[i].card.r == 14 &&
                        seat == g.hakem,
                  ),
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
            // our determination cards (rel 0): face-up (public)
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
                    fontSize: (MediaQuery.sizeOf(context).width * 0.064)
                        .clamp(13.0, 17.0),
                    fontWeight: FontWeight.w900,
                    color: GameColors.gold,
                    shadows: [
                      Shadow(
                          color: Color(0xAA000000),
                          blurRadius: 8,
                          offset: Offset(0, 2)),
                    ]),
              ),
            ),
          ],
        );
      },
    );
  }
}
