import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Card;

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/screen_scaffold.dart';

class _Seat {
  final int seat;
  final String name;
  final String avatar;
  final String frame;
  final int level;
  final bool bot;
  final bool ai;
  const _Seat(this.seat, this.name, this.avatar, this.frame, this.level,
      this.bot, this.ai);

  factory _Seat.fromJson(Map<String, dynamic> j) => _Seat(
        (j['seat'] as num?)?.toInt() ?? 0,
        '${j['name'] ?? ''}',
        '${j['avatar'] ?? 'av_cyrus'}',
        '${j['frame'] ?? 'fr_basic'}',
        (j['level'] as num?)?.toInt() ?? 1,
        j['bot'] == true,
        j['ai'] == true,
      );
}

String _rankLabel(int r) => switch (r) {
      14 => 'A',
      13 => 'K',
      12 => 'Q',
      11 => 'J',
      _ => faNum(r),
    };

/// Authoritative online match (web Match.tsx): polls the server view
/// every second, posts play/trump/chat/resume/leave actions.
class OnlineMatchScreen extends StatefulWidget {
  final ApiClient api;
  final int matchId;

  const OnlineMatchScreen(
      {super.key, required this.api, required this.matchId});

  @override
  State<OnlineMatchScreen> createState() => _OnlineMatchScreenState();
}

class _OnlineMatchScreenState extends State<OnlineMatchScreen> {
  Map<String, dynamic>? _view;
  Map<String, dynamic>? _game;
  List<_Seat> _seats = [];
  int _you = 0;
  bool _busy = false;
  bool _showResult = false;
  String? _error;
  int _skew = 0;
  String _prevActorKey = '';
  Timer? _poll;
  final _rng = Random();

  Map<String, dynamic> get _g => _game ?? const {};
  String get _phase => '${_g['phase'] ?? 'trump'}';
  int get _turn => (_g['turn'] as num?)?.toInt() ?? -1;
  int get _hakem => (_g['hakem'] as num?)?.toInt() ?? 0;
  int get _actor => _phase == 'trump' ? _hakem : _turn;

  String _actionId() =>
      '${DateTime.now().microsecondsSinceEpoch}${_rng.nextInt(100000)}';

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.matchView(widget.matchId);
      if (!mounted) return;
      final game =
          r['game'] is Map ? Map<String, dynamic>.from(r['game'] as Map) : null;
      final seats = <_Seat>[
        for (final e in (r['seats'] as List? ?? []))
          if (e is Map) _Seat.fromJson(Map<String, dynamic>.from(e)),
      ];
      final you = (r['you'] as num?)?.toInt() ?? 0;
      final serverNow = (r['serverNow'] as num?)?.toInt() ?? 0;
      _skew = serverNow - DateTime.now().millisecondsSinceEpoch;

      // Turn sound when the action reaches me.
      final phase = '${game?['phase'] ?? ''}';
      final turn = (game?['turn'] as num?)?.toInt() ?? -1;
      final hakem = (game?['hakem'] as num?)?.toInt() ?? -1;
      final actor = phase == 'trump' ? hakem : turn;
      final seq = (game?['seq'] as num?)?.toInt() ?? 0;
      final key = '$phase:$actor:$seq';
      if (actor == you && key != _prevActorKey && phase == 'play') {
        GameAudio.turn();
      }
      _prevActorKey = key;

      setState(() {
        _view = r;
        _game = game;
        _seats = seats;
        _you = you;
        _error = null;
        if (r['result'] != null && !_showResult) {
          _showResult = true;
          final result = Map<String, dynamic>.from(r['result'] as Map);
          final won = (result['winnerTeam'] as num?)?.toInt() == you % 2;
          if (won) {
            GameAudio.win();
          } else {
            GameAudio.lose();
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      if (_view == null) {
        setState(() =>
            _error = e is ApiException ? errorFa(e.code) : errorFa('network'));
      }
    }
  }

  Future<void> _act(Map<String, dynamic> body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.matchAction(widget.matchId, body);
      await _load();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
      await _load();
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  _Seat _seatBySeat(int seat) =>
      _seats.firstWhere((s) => s.seat == seat,
          orElse: () => _Seat(seat, 'بازیکن', 'av_cyrus', 'fr_basic', 1, false, false));

  String _name(int seat) => _seatBySeat(seat).name;

  int _rel(int seat) => (seat - _you + 4) % 4;

  List<Card> _parseCards(dynamic v) => [
        for (final e in (v as List? ?? []))
          if (e is String && Card.tryParse(e) != null) Card.tryParse(e)!,
      ];

  List<PlayedCard> _parseTrick() {
    final out = <PlayedCard>[];
    for (final e in ((_g['trick'] as List?) ?? [])) {
      if (e is Map) {
        final raw = e['card'];
        final cardId = raw is Map
            ? '${raw['s'] ?? ''}${raw['r'] ?? ''}'.toUpperCase()
            : '$raw'.toUpperCase();
        final card = Card.tryParse(cardId);
        if (card != null) {
          out.add(PlayedCard((e['seat'] as num?)?.toInt() ?? 0, card));
        }
      }
    }
    return out;
  }

  List<int> _intList(dynamic v) =>
      [for (final e in (v as List? ?? [])) (e as num?)?.toInt() ?? 0];

  Alignment _alignForRel(int rel) => switch (rel) {
        0 => Alignment.bottomCenter,
        1 => Alignment.centerRight,
        2 => Alignment.topCenter,
        _ => Alignment.centerLeft,
      };

  Suit? get _trumpSuit {
    final t = _g['trump'];
    if (t == null) return null;
    return suits.firstWhere((s) => s.letter == '$t', orElse: () => Suit.s);
  }

  int? get _deadlineSecs {
    final d = (_view?['deadline'] as num?)?.toInt();
    if (d == null) return null;
    final left =
        ((d - (DateTime.now().millisecondsSinceEpoch + _skew)) / 1000)
            .ceil();
    return left.clamp(0, 999);
  }

  Future<void> _confirmLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GameColors.panel,
        title: const Text('ترک بازی؟',
            style: TextStyle(color: GameColors.gold, fontSize: 17)),
        content: const Text(
          'با ترک بازی، جریمه‌ی محرومیت از بازی آنلاین برایتان ثبت می‌شود و اگر تیمتان ببرد، جایزه‌ای نمی‌گیرید.',
          style: TextStyle(fontSize: 13, color: Colors.white70, height: 1.7),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('ادامه‌ی بازی')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE5484D),
                foregroundColor: Colors.white),
            child: const Text('ترک بازی'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.matchAction(widget.matchId, {'type': 'leave'});
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  Future<void> _openChat() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GameColors.panel,
        title: const Text('پیام سریع',
            style: TextStyle(color: GameColors.gold, fontSize: 17)),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in quickChat)
              ActionChip(
                label: Text(q.$2),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _act({'type': 'chat', 'code': q.$1});
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_view == null) {
      return GameBackground(
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: GameColors.gold),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: const TextStyle(color: Colors.white54)),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final result = _view!['result'];
    return GameBackground(
      child: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _topBar(),
                if (_view!['canResume'] == true)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: FilledButton(
                      onPressed: _busy ? null : () => _act({'type': 'resume'}),
                      style: FilledButton.styleFrom(
                          backgroundColor: GameColors.gold,
                          foregroundColor: const Color(0xFF2A1D00)),
                      child: const Text('اتصال برگشت — ادامه‌ی بازی'),
                    ),
                  ),
                _seatBadge(_seatBySeat((_you + 2) % 4), small: false),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      children: [
                        SizedBox(
                            width: 92,
                            child: Center(
                                child:
                                    _seatBadge(_seatBySeat((_you + 3) % 4)))),
                        Expanded(child: _centerTrick()),
                        SizedBox(
                            width: 92,
                            child: Center(
                                child: _seatBadge(_seatBySeat((_you + 1) % 4)))),
                      ],
                    ),
                  ),
                ),
                _latestChat(),
                _banner(),
                _playerRow(),
                _handArea(),
                const SizedBox(height: 8),
              ],
            ),
            if (_showResult && result is Map)
              _resultOverlay(Map<String, dynamic>.from(result)),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    final hands = _intList(_g['handsWon']);
    final tricks = _intList(_g['tricksWon']);
    String at(List<int> l, int i) => i < l.length ? faNum(l[i]) : '۰';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: _confirmLeave,
            icon: const Icon(Icons.arrow_back, color: Colors.white70),
            tooltip: 'بازگشت',
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: panelDecoration(),
              child: Text(
                'دست ${faNum((_g['handNo'] as num?)?.toInt() ?? 1)}  •  دست‌ها: ${at(hands, _you % 2)} — ${at(hands, 1 - _you % 2)}  •  تریک‌ها: ${at(tricks, _you % 2)} — ${at(tricks, 1 - _you % 2)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ),
          IconButton(
            onPressed: _openChat,
            icon: const Icon(Icons.chat_bubble_outline, color: GameColors.gold),
            tooltip: 'پیام سریع',
          ),
        ],
      ),
    );
  }

  Widget _seatBadge(_Seat info, {bool small = true}) {
    final counts = _intList(_g['handCounts']);
    final count =
        info.seat < counts.length ? counts[info.seat] : 0;
    final isTurn = _actor == info.seat &&
        (_phase == 'play' || _phase == 'trump');
    final isHakem = _hakem == info.seat;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: isTurn ? GameColors.gold : Colors.transparent,
                width: 2.5),
          ),
          child: AvatarWidget(
              avatar: info.avatar, frame: info.frame, size: small ? 40 : 44),
        ),
        const SizedBox(height: 4),
        Text(info.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
        Text(
          info.ai
              ? 'هوش مصنوعی'
              : isHakem
                  ? '👑 حاکم'
                  : '$count برگ',
          style: TextStyle(
              fontSize: 11,
              color: isHakem ? GameColors.gold : Colors.white54),
        ),
      ],
    );
  }

  Widget _centerTrick() {
    final trick = _parseTrick();
    final trump = _trumpSuit;
    final trickWinner = (_g['trickWinner'] as num?)?.toInt();
    final handResult = _g['handResult'] is Map
        ? Map<String, dynamic>.from(_g['handResult'] as Map)
        : null;
    return Stack(
      children: [
        if (trump != null)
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
              child: Text(trump.symbol,
                  style: TextStyle(
                      fontSize: 23,
                      color: trump.isRed
                          ? const Color(0xFFFF6A6A)
                          : Colors.white)),
            ),
          ),
        for (final p in trick)
          Align(
            alignment: _alignForRel(_rel(p.seat)),
            child: _playingCard(p.card,
                width: 54,
                height: 76,
                highlighted:
                    _phase == 'trickDone' && trickWinner == p.seat),
          ),
        if (trick.isEmpty && _phase == 'handDone' && handResult != null)
          Align(
            alignment: Alignment.center,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: panelDecoration(highlighted: true),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    (handResult['winnerTeam'] as num?)?.toInt() == _you % 2
                        ? 'دست را شما بردید'
                        : 'دست را حریف برد',
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: GameColors.gold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'تریک‌ها: ${faNum(((handResult['tricks'] as List?)?[ _you % 2] as num?)?.toInt() ?? 0)} — ${faNum(((handResult['tricks'] as List?)?[1 - _you % 2] as num?)?.toInt() ?? 0)}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
        if (_phase == 'matchDone')
          const Align(
              alignment: Alignment.center,
              child: Text('🏆', style: TextStyle(fontSize: 44))),
      ],
    );
  }

  Widget _latestChat() {
    final chat = (_view?['chat'] as List?) ?? [];
    if (chat.isEmpty) return const SizedBox.shrink();
    final last = chat.last;
    if (last is! Map) return const SizedBox.shrink();
    final seat = (last['seat'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0x73000000),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text('${_name(seat)}: ${quickChatText('${last['code']}')}',
              style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ),
      ),
    );
  }

  String _bannerText() {
    switch (_phase) {
      case 'trump':
        return _hakem == _you
            ? 'شما حاکم هستید؛ حکم را انتخاب کنید'
            : 'حاکم: ${_name(_hakem)} — در حال انتخاب حکم…';
      case 'play':
        return _turn == _you ? 'نوبت شماست' : '${_name(_turn)} در حال بازی…';
      case 'trickDone':
        final w = (_g['trickWinner'] as num?)?.toInt();
        return w == null ? '' : 'تریک را ${_name(w)} برد';
      case 'handDone':
        return 'دست تمام شد';
      case 'matchDone':
        return 'بازی تمام شد';
      default:
        return '';
    }
  }

  Widget _banner() {
    final choosingTrump = _phase == 'trump' && _hakem == _you;
    final secs = _deadlineSecs;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: panelDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(_bannerText(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: GameColors.gold)),
              ),
              if (secs != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: secs <= 5
                        ? const Color(0xFF5B1D1D)
                        : const Color(0x40000000),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('⏱ ${faNum(secs)}',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ],
            ],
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
                      onTap: _busy
                          ? null
                          : () {
                              GameAudio.trump();
                              _act({
                                'type': 'trump',
                                'suit': suit.letter,
                                'actionId': _actionId(),
                              });
                            },
                      child: Container(
                        width: 50,
                        height: 50,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0x40000000),
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: GameColors.gold, width: 1.5),
                        ),
                        child: Text(suit.symbol,
                            style: TextStyle(
                                fontSize: 26,
                                color: suit.isRed
                                    ? const Color(0xFFFF6A6A)
                                    : Colors.white)),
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
    final me = _seatBySeat(_you);
    final counts = _intList(_g['handCounts']);
    final count = _you < counts.length ? counts[_you] : _parseCards(_g['hand']).length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          AvatarWidget(avatar: me.avatar, frame: me.frame, size: 30),
          const SizedBox(width: 8),
          Flexible(
            child: Text(me.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.white)),
          ),
          if (_hakem == _you) ...[
            const SizedBox(width: 8),
            const Text('👑 حاکم',
                style: TextStyle(fontSize: 12, color: GameColors.gold)),
          ],
          const Spacer(),
          Text('$count برگ',
              style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _handArea() {
    final hand = _parseCards(_g['hand']);
    final myTurn = _phase == 'play' && _turn == _you;
    final legalIds = {
      for (final c in _parseCards(_g['legal'])) c.id,
    };
    if (hand.isEmpty) return const SizedBox(height: 108);
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        itemCount: hand.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final c = hand[i];
          final isLegal = legalIds.contains(c.id);
          return Transform.translate(
            offset: Offset(0, isLegal && myTurn ? -8 : 0),
            child: Opacity(
              opacity: myTurn && !isLegal ? 0.45 : 1,
              child: _playingCard(
                c,
                width: 60,
                height: 86,
                highlighted: isLegal && myTurn,
                isTrumpCard: c.s == _trumpSuit,
                onTap: myTurn && isLegal && !_busy
                    ? () {
                        GameAudio.playCard();
                        _act({
                          'type': 'play',
                          'card': c.id,
                          'actionId': _actionId(),
                        });
                      }
                    : null,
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
        border:
            Border.all(color: borderColor, width: highlighted ? 3 : 1.5),
        boxShadow: const [
          BoxShadow(
              color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(_rankLabel(card.r),
              style: TextStyle(
                  fontSize: width * 0.34,
                  fontWeight: FontWeight.w900,
                  color: color,
                  height: 1)),
          Text(card.s.symbol,
              style: TextStyle(
                  fontSize: width * 0.44, color: color, height: 1.1)),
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

  Widget _resultOverlay(Map<String, dynamic> result) {
    final winnerTeam = (result['winnerTeam'] as num?)?.toInt() ?? 0;
    final myTeam = _you % 2;
    final won = winnerTeam == myTeam;
    final handsWon = _intList(result['handsWon']);
    String at(int i) => i < handsWon.length ? faNum(handsWon[i]) : '۰';
    final players = <Map<String, dynamic>>[
      for (final e in (result['players'] as List? ?? []))
        if (e is Map) Map<String, dynamic>.from(e),
    ]..sort((a, b) {
        final ra = _rel((a['seat'] as num?)?.toInt() ?? 0);
        final rb = _rel((b['seat'] as num?)?.toInt() ?? 0);
        return ra.compareTo(rb);
      });
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xB3000000),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 28),
            padding: const EdgeInsets.all(20),
            decoration: panelDecoration(highlighted: true),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(won ? '🏆' : '😔', style: const TextStyle(fontSize: 48)),
                const SizedBox(height: 6),
                Text(won ? 'پیروزی!' : 'باخت',
                    style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: won ? GameColors.gold : Colors.white)),
                const SizedBox(height: 4),
                Text('نتیجه دست‌ها: ${at(myTeam)} — ${at(1 - myTeam)}',
                    style: const TextStyle(fontSize: 13, color: Colors.white70)),
                const SizedBox(height: 12),
                for (final p in players)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: (p['seat'] as num?)?.toInt() == _you
                          ? const Color(0x33ECBF62)
                          : const Color(0x40000000),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        AvatarWidget(
                            avatar: '${p['avatar'] ?? 'av_cyrus'}',
                            frame: '${p['frame'] ?? 'fr_basic'}',
                            size: 34),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${p['name'] ?? ''}${p['left'] == true ? ' (ترک بازی)' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Text(
                          p['won'] == true ? '✓ برد' : 'باخت',
                          style: TextStyle(
                              fontSize: 11,
                              color: p['won'] == true
                                  ? const Color(0xFF7BE0A8)
                                  : Colors.white54),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${((p['coins'] as num?)?.toInt() ?? 0) > 0 ? '+' : ''}${faNum((p['coins'] as num?)?.toInt() ?? 0)} 🪙',
                          style: const TextStyle(
                              fontSize: 12, color: GameColors.gold),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  style: FilledButton.styleFrom(
                      backgroundColor: GameColors.gold,
                      foregroundColor: const Color(0xFF2A1D00),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 28, vertical: 12)),
                  child: const Text('بازگشت به خانه',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
