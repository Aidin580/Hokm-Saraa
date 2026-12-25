import 'dart:math';

import 'hokm_engine.dart';

/// Hokm AI — Dart port of src/lib/hokm/ai.ts. It only receives a
/// PlayerView (what that seat legitimately knows). Difficulty changes
/// decision quality only.

enum AiLevel { easy, medium, hard }

final _secure = Random.secure();
int _secureInt(int n) => n <= 1 ? 0 : _secure.nextInt(n);

Card _pick(List<Card> a, Rng rng) => a[rng(a.length)];
Card _lowest(List<Card> a) => a.reduce((m, c) => c.r < m.r ? c : m);
Card _highest(List<Card> a) => a.reduce((m, c) => c.r > m.r ? c : m);

Suit _pickSuit(List<Suit> a, Rng rng) => a[rng(a.length)];

Suit aiTrump(List<Card> hand, AiLevel level, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  int score(Suit s) {
    final cs = hand.where((c) => c.s == s).toList();
    var high = 0;
    for (final c in cs) {
      high += c.r >= 14 ? 4 : c.r == 13 ? 3 : c.r == 12 ? 2 : c.r == 11 ? 1 : 0;
    }
    final hard = level == AiLevel.hard;
    return (cs.length * (hard ? 3 : 2.5)).round() +
        high +
        (hard && cs.length >= 3 && cs.any((c) => c.r == 14) ? 2 : 0);
  }

  if (level == AiLevel.easy && rand(100) < 45) return _pickSuit(suits, rand);
  var best = suits.first;
  var bestScore = score(best);
  final ties = <Suit>[];
  for (final s in suits.sublist(1)) {
    final sc = score(s);
    if (sc > bestScore) {
      bestScore = sc;
      best = s;
      ties.clear();
    } else if (sc == bestScore) {
      ties.add(s);
    }
  }
  if (ties.isNotEmpty) {
    ties.add(best);
    return _pickSuit(ties, rand);
  }
  return best;
}

Card aiPlay(PlayerView v, AiLevel level, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  final legal = v.legal;
  if (legal.isEmpty) throw StateError('no legal cards');
  if (legal.length == 1) return legal[0];
  if (level == AiLevel.easy) return _pick(legal, rand);
  return v.trick.isEmpty ? _lead(v, level, rand) : _follow(v, level, rand);
}

// ---- knowledge helpers (public info only) ----
List<Card> _unseen(PlayerView v, Suit s) {
  final seen = <Card>{
    for (final h in v.history) h.card,
    for (final c in v.hand) c,
  };
  return newDeck().where((c) => c.s == s && !seen.contains(c)).toList();
}

bool _isMaster(PlayerView v, Card c) =>
    _unseen(v, c.s).every((u) => u.r < c.r);

bool _knownVoid(PlayerView v, int seat, Suit s) => v.history
    .any((h) => h.seat == seat && h.lead == s && h.card.s != s);

Card _lead(PlayerView v, AiLevel level, Rng rng) {
  final hand = v.hand;
  final trump = v.trump;
  final nonTrump = hand.where((c) => c.s != trump).toList();
  if (level == AiLevel.medium) {
    final aces = nonTrump.where((c) => c.r == 14).toList();
    if (aces.isNotEmpty) return _pick(aces, rng);
    if (nonTrump.isNotEmpty) {
      return rng(100) < 30 ? _highest(nonTrump) : _lowest(nonTrump);
    }
    return _highest(hand);
  }
  // hard
  final opp = [(v.seat + 1) % 4, (v.seat + 3) % 4];
  final trumpsOut = trump != null ? _unseen(v, trump).length : 0;
  final masters = nonTrump
      .where((c) =>
          _isMaster(v, c) &&
          (trumpsOut == 0 || !opp.any((o) => _knownVoid(v, o, c.s))))
      .toList();
  if (masters.isNotEmpty) return _highest(masters);
  final myTrumps = hand.where((c) => c.s == trump).toList();
  if (trump != null &&
      teamOf(v.seat) == teamOf(v.hakem) &&
      myTrumps.length >= 4 &&
      trumpsOut > 0) {
    return _isMaster(v, _highest(myTrumps))
        ? _highest(myTrumps)
        : _lowest(myTrumps);
  }
  if (trump != null &&
      myTrumps.isNotEmpty &&
      _isMaster(v, _highest(myTrumps)) &&
      myTrumps.length >= 3) {
    return _highest(myTrumps);
  }
  if (nonTrump.isNotEmpty) {
    final bySuit = suits
        .map((s) => nonTrump.where((c) => c.s == s).toList())
        .where((a) => a.isNotEmpty)
        .toList();
    final safe = bySuit
        .where((a) => !opp.any((o) => _knownVoid(v, o, a[0].s)))
        .toList();
    final pool = safe.isNotEmpty ? safe : bySuit;
    pool.sort((a, b) => a.length.compareTo(b.length));
    return _lowest(pool[0]);
  }
  return _lowest(hand);
}

Card _follow(PlayerView v, AiLevel level, Rng rng) {
  final legal = v.legal;
  final leadSuit = v.trick[0].card.s;
  final winSeat = trickWinnerOf(v.trick, v.trump);
  final winCard = v.trick.firstWhere((p) => p.seat == winSeat).card;
  final partnerWinning = teamOf(winSeat) == teamOf(v.seat);
  final last = v.trick.length == 3;
  bool beats(Card c) =>
      trickWinnerOf([...v.trick, PlayedCard(v.seat, c)], v.trump) == v.seat;
  final winners = legal.where(beats).toList();
  final hasLead = legal[0].s == leadSuit;

  if (partnerWinning) {
    if (level == AiLevel.hard &&
        !last &&
        !_isMaster(v, winCard) &&
        winCard.s != v.trump) {
      final m = winners.where((c) => _isMaster(v, c)).toList();
      if (m.isNotEmpty && winCard.r < 11) return _lowest(m);
    }
    return _discard(v, legal, hasLead, level);
  }
  if (winners.isNotEmpty) {
    if (level == AiLevel.hard && !last && hasLead && winners.length > 1) {
      final sure = winners.where((c) => _isMaster(v, c)).toList();
      if (sure.isNotEmpty) return _lowest(sure);
    }
    return _lowest(winners);
  }
  return _discard(v, legal, hasLead, level);
}

Card _discard(PlayerView v, List<Card> legal, bool hasLead, AiLevel level) {
  if (hasLead) return _lowest(legal);
  final nonTrump = legal.where((c) => c.s != v.trump).toList();
  if (nonTrump.isEmpty) return _lowest(legal);
  if (level == AiLevel.hard) {
    final bySuit = suits
        .map((s) => nonTrump.where((c) => c.s == s).toList())
        .where((a) => a.isNotEmpty)
        .toList();
    final weak = bySuit.where((a) => _highest(a).r < 13).toList();
    final pool = weak.isNotEmpty ? weak : bySuit;
    pool.sort((a, b) => b.length.compareTo(a.length));
    return _lowest(pool[0]);
  }
  return _lowest(nonTrump);
}

bool inHand(List<Card> hand, Card c) => hand.any((h) => sameCard(h, c));

// ---- house-ability decisions (mirror of ai.ts) ----
bool aiRedealWants(List<Card> hand, AiLevel level, int used, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  if (!hand.every((c) => c.r < 10)) return false;
  if (level == AiLevel.hard) return used < 3;
  if (level == AiLevel.medium) return used < 2 && rand(100) < 70;
  return used < 1 && rand(100) < 35;
}

bool aiTekWants(AiLevel level, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  if (level == AiLevel.hard) return rand(100) < 85;
  if (level == AiLevel.medium) return rand(100) < 65;
  return rand(100) < 30;
}

/// Partner's return card for tek-kart: weakest non-trump card.
Card aiTekCard(PlayerView v, AiLevel level, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  if (level == AiLevel.easy) return v.hand[rand(v.hand.length)];
  final nonTrump = v.hand.where((c) => c.s != v.trump).toList();
  return _lowest(nonTrump.isNotEmpty ? nonTrump : v.hand);
}
