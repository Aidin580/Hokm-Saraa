import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Card;

import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../game/hokm_ai.dart';
import '../game/hokm_engine.dart';
import '../widgets/dialogs.dart';
import '../widgets/ui_kit.dart';
import '../widgets/game_background.dart';
import '../widgets/table.dart';
import 'result_screen.dart';
import '../core/strings.dart';

final _aiRng = Random();

/// Offline bot pacing with human-like jitter: base cooldowns stay
/// as tuned, but no two bot actions land on the same beat.
int _aiPause(int base) => (base * (0.75 + _aiRng.nextDouble() * 0.5)).round();

// Bot name/avatar pairs are GENDER-MATCHED (portraits verified
// against assets): male names get male portraits, female names
// get female ones. av_cat's portrait (02.webp) is a hooded woman,
// while av_owl/av_eagle are men — Shirin/Mehrnaz previously drew
// those male portraits (device report).
List<(String, String)> get _botPool => <(String, String)>[
  (s('name_bahram'), 'av_wolf'),
  (s('name_shirin'), 'av_tiger'),
  (s('name_arash'), 'av_bear'),
  (s('name_niloufar'), 'av_cat'),
  (s('name_kaveh'), 'av_lion'),
  (s('name_mehrnaz'), 'av_khanom2'),
];

/// Offline match vs 3 AI (web OfflineMatch + useOfflineMatch): human is
/// seat 0, partner seat 2; AI turns advance on a 120ms timer with
/// human-paced pauses between plays.
class OfflineMatchScreen extends StatefulWidget {
  final Me me;
  final int handsLength; // 3 | 5 | 7
  final AiLevel level;
  final VoidCallback? onProfileSelf;

  OfflineMatchScreen({
    super.key,
    required this.me,
    required this.handsLength,
    required this.level,
    this.onProfileSelf,
  });

  @override
  State<OfflineMatchScreen> createState() => _OfflineMatchScreenState();
}

class _OfflineMatchScreenState extends State<OfflineMatchScreen> {
  late GameState _st;
  late List<TableSeatInfo> _seats;
  Timer? _timer;
  DateTime _pauseUntil = DateTime.now();
  DateTime? _humanTrumpSince; // human-hakem pick window start (offline cap)
  DateTime? _tekStageAt; // when the current tek stage was entered (offline deadlines)
  String? _tekStageKey;
  bool _finished = false;
  bool _leaving = false;
  // Unique per game (regenerated in _newGame): TableView latches the
  // hakem reveal per matchKey, so a constant key would suppress the
  // ceremony on every replay after the first.
  String _matchKey = 'offline';

  List<TableSeatInfo> _makeSeats() {
    final pool = List<(String, String)>.from(_botPool)
      ..shuffle(Random());
    return [
      TableSeatInfo(
        seat: 0,
        name: widget.me.username,
        avatar: widget.me.avatar,
        frame: widget.me.frame,
        level: widget.me.level,
        publicId: widget.me.publicId,
        bot: false,
        ai: false,
        cardBack: widget.me.cardBack.isEmpty ? 'cb_classic' : widget.me.cardBack,
      ),
      for (var i = 0; i < 3; i++)
        TableSeatInfo(
          seat: i + 1,
          name: pool[i].$1,
          avatar: pool[i].$2,
          frame: 'fr_basic',
          level: 1,
          bot: true,
          ai: true,
          cardBack: 'cb_classic',
        ),
    ];
  }

  void _newGame() {
    _matchKey = 'offline-${DateTime.now().microsecondsSinceEpoch}';
    _st = createGame(widget.handsLength);
    _seats = _makeSeats();
    _finished = false;
    _pauseUntil = DateTime.now().add(Duration(
        milliseconds: 3000 + (_st.hakemReveal?.length ?? 4) * 150));
  }

  @override
  void initState() {
    super.initState();
    _newGame();
    _timer = Timer.periodic(Duration(milliseconds: 120), _tick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick(Timer _) {
    if (!mounted || _finished || _leaving) return;
    final now = DateTime.now();
    if (now.isBefore(_pauseUntil)) return;
    final s = _st;
    if (s.phase != Phase.trump) _humanTrumpSince = null;
    final tekKey = s.tekStage == null
        ? null
        : '${s.handNo}|${s.tekStage}|${s.pendingExchange?.from}';
    if (tekKey != _tekStageKey) {
      _tekStageKey = tekKey;
      _tekStageAt = now;
    }
    try {
      if (s.phase == Phase.trickDone) {
        resolveTrick(s);
        if (s.phase == Phase.handDone) {
          _pauseUntil = now.add(Duration(milliseconds: 4500));
        } else if (s.phase == Phase.matchDone) {
          _pauseUntil = now.add(Duration(milliseconds: 2200));
        }
      } else if (s.phase == Phase.handDone) {
        nextHand(s);
        _pauseUntil = now.add(Duration(milliseconds: 2600));
      } else if (s.phase == Phase.matchDone) {
        _finished = true;
      } else if (s.phase == Phase.trump) {
        if (s.hakem == 0) {
          // Human hakem offline: cap the pick window at 15s (the
          // drain window the table shows) - an idle hakem used
          // to stall the offline table forever. Expiry picks the
          // same suit the bot hakem would.
          _humanTrumpSince ??= now;
          if (now.difference(_humanTrumpSince!) >=
              const Duration(seconds: 15)) {
            chooseTrump(s, 0, aiTrump(s.hands[0], widget.level));
            _humanTrumpSince = null;
            _pauseUntil = now.add(const Duration(milliseconds: 1800));
          }
          return;
        }
        if (canRedeal(s, s.hakem) &&
            aiRedealWants(s.hands[s.hakem], widget.level, s.redealsUsed)) {
          redeal(s, s.hakem);
          _pauseUntil = now.add(Duration(milliseconds: 1500));
        } else {
          chooseTrump(s, s.hakem, aiTrump(s.hands[s.hakem], widget.level));
          _pauseUntil = now.add(Duration(milliseconds: 1800));
        }
      } else if (s.tekStage != null) {
        // Single-trump window: bots decide in turn; the human gets
        // the full 10s to tap DECLARE/PASS (auto-pass on expiry),
        // the partner gets 10s to give a card (auto-weakest on
        // expiry), then the closing announce holds ~3s.
        if (s.tekStage == 'decide') {
          var acted = false;
          for (final seat in [1, 2, 3]) {
            if (canTek(s, seat)) {
              int? rank;
              for (final c in s.hands[seat]) {
                if (c.s == s.trump) rank = c.r;
              }
              tekDecide(s, seat, aiTekWants(widget.level, rank));
              _pauseUntil = now.add(Duration(milliseconds: _aiPause(900)));
              acted = true;
              break;
            }
          }
          if (!acted) {
            if (canTek(s, 0) &&
                _tekStageAt != null &&
                now.difference(_tekStageAt!).inSeconds >= 10) {
              tekDecide(s, 0, false);
              _pauseUntil = now.add(Duration(milliseconds: 600));
            } else {
              return;
            }
          }
        } else if (s.tekStage == 'exchange') {
          final p = s.pendingExchange!;
          final partner = (p.from + 2) % 4;
          if (partner != 0) {
            final give = aiTekCard(viewFor(s, partner), widget.level);
            respondTek(s, partner, give);
            _pauseUntil = now.add(Duration(milliseconds: _aiPause(1200)));
          } else if (_tekStageAt != null &&
              now.difference(_tekStageAt!).inSeconds >= 10) {
            final give = aiTekCard(viewFor(s, 0), widget.level);
            respondTek(s, 0, give);
            _pauseUntil = now.add(Duration(milliseconds: 800));
          } else {
            return;
          }
        } else {
          // announce
          if (_tekStageAt != null &&
              now.difference(_tekStageAt!).inMilliseconds >= 2800) {
            finishTekAnnounce(s);
            _pauseUntil = now.add(Duration(milliseconds: 600));
          } else {
            return;
          }
        }
      } else if (s.phase == Phase.play) {
        if (s.turn == 0 || s.turn == -1) return;
        final botCard = aiPlay(viewFor(s, s.turn), widget.level);
        playCard(s, s.turn, botCard);
        // Cooldown between plays so cards never land
        // back-to-back; a played trump gets extra airtime
        // for its burst/shake effect.
        _pauseUntil = now.add(Duration(
            milliseconds: _aiPause(s.phase == Phase.trickDone
                ? 1700
                : (botCard.s == s.trump ? 1150 : 950))));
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
    if (s.phase != Phase.play || s.turn != 0 || s.tekStage != null) return;
    try {
      playCard(s, 0, c);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(Duration(
        milliseconds: _aiPause(s.phase == Phase.trickDone
            ? 1700
            : (c.s == s.trump ? 1150 : 950))));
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
    _pauseUntil = DateTime.now().add(Duration(milliseconds: 1800));
    setState(() {});
  }

  void _redeal() {
    if (_finished) return;
    final s = _st;
    if (s.phase != Phase.trump || s.hakem != 0) return;
    try {
      redeal(s, 0);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(Duration(milliseconds: 1400));
    setState(() {});
  }

  void _tek() {
    if (_finished) return;
    final s = _st;
    try {
      tekDecide(s, 0, true);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(Duration(milliseconds: 1500));
    setState(() {});
  }

  void _tekPass() {
    if (_finished) return;
    final s = _st;
    try {
      tekDecide(s, 0, false);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(Duration(milliseconds: 700));
    setState(() {});
  }

  void _tekGive(Card c) {
    final s = _st;
    try {
      // The giver is always US (seat 0): the prompt only shows
      // when our partner declared and partnerOf(declarer) == 0.
      // respondTek validates exactly that, so passing any other
      // seat throws 'not_exchange_partner' and the give silently
      // never happens (vc104 device report: chosen card stayed
      // in hand, only the 10s auto-give weakest went through).
      respondTek(s, 0, c);
    } catch (_) {
      return;
    }
    _pauseUntil = DateTime.now().add(Duration(milliseconds: _aiPause(1200)));
    setState(() {});
  }

  Future<void> _menu() async {
    if (_leaving || _finished) return;
    setState(() => _leaving = true);
    final leave = await showLeaveConfirm(context, online: false);
    if (!mounted) return;
    setState(() => _leaving = false);
    if (leave && mounted) safePop(context);
  }

  MatchResultData _result() {
    final s = _st;
    return MatchResultData(
      winnerTeam: s.winnerTeam ?? 0,
      handsWon: List<int>.from(s.handsWon),
      players: [
        for (final si in _seats)
          ResultPlayer(
            seat: si.seat,
            name: si.name,
            avatar: si.avatar,
            frame: si.frame,
            bot: si.bot,
            won: teamOf(si.seat) == (s.winnerTeam ?? 0),
            levelBefore: si.level,
            levelAfter: si.level,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final now = DateTime.now();
    final startsIn = _pauseUntil.difference(now).inMilliseconds;
    final feltItem = shopItemById[widget.me.tableSkin];
    final felt = <(Color, Color)>[
      (
        feltItem == null
            ? Color(0xFF1C7A52)
            : parseHexColor(feltItem.color1),
        feltItem == null
            ? Color(0xFF0D4A30)
            : parseHexColor(feltItem.color2),
      )
    ];
    return BodyGradient(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 512),
            child: Stack(
              children: [
                AbsorbPointer(
                  absorbing: _finished,
                  child: TableView(
                    you: 0,
              game: viewFor(_st, 0),
              seats: _seats,
              felt2: felt,
              tableArt: 'assets/tables/offline.webp',
              myBack: widget.me.cardBack.isEmpty
                  ? 'cb_classic'
                  : widget.me.cardBack,
              matchKey: _matchKey,
              startsInMs: startsIn,
              // Offline is patient: the table never auto-plays the
              // human's trick turn, so no drain is drawn on it.
              offline: true,
              onPlay: _playCard,
              onTrump: _chooseTrump,
              onRedeal: _redeal,
              onTek: _tek,
              onTekPass: _tekPass,
              onExchangeGive: _tekGive,
              onProfile: (seat) {
                    if (seat == 0) widget.onProfileSelf?.call();
                  },
                  onMenu: _menu,
                ),
                ),
                if (_finished)
                  Positioned.fill(
                    child: ResultPopup(
                      result: _result(),
                      offline: true,
                      you: 0,
                      onBackHome: () => safePop(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// '#rrggbb' → Color (catalog felt colors).
Color parseHexColor(String hex) {
  var h = hex.replaceAll('#', '');
  if (h.length == 6) h = 'FF$h';
  return Color(int.parse(h, radix: 16));
}
