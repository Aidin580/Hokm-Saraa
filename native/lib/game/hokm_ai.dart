import 'dart:math';

import 'hokm_engine.dart';

/// Hokm AI — Dart port of src/lib/hokm/ai.ts. It only receives a
/// PlayerView (what that seat legitimately knows). Difficulty changes
/// decision quality only: easy plays randomly, medium and hard share
/// one strong heuristic and differ by blunder rate (medium ~7%,
/// hard ~2%), with hard also using master-card preferences.

enum AiLevel { easy, medium, hard }

final _secure = Random.secure();
int _secureInt(int n) => n <= 1 ? 0 : _secure.nextInt(n);

Card _pick(List<Card> a, Rng rng) => a[rng(a.length)];
Card _lowest(List<Card> a) => a.reduce((m, c) => c.r < m.r ? c : m);
Card _highest(List<Card> a) => a.reduce((m, c) => c.r > m.r ? c : m);
int _honorSum(List<Card> cs) => cs.fold(0, (acc, c) => acc + c.r);

Suit _pickSuit(List<Suit> a, Rng rng) => a[rng(a.length)];

Suit aiTrump(List<Card> hand, AiLevel level, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  double score(Suit s) {
    final cs = hand.where((c) => c.s == s).toList();
    var high = 0.0;
    for (final c in cs) {
      high += c.r >= 14 ? 4 : c.r == 13 ? 3 : c.r == 12 ? 2 : c.r == 11 ? 1 : 0;
    }
    // Void/singleton side suits are ruffing power once trump is set.
    var shortage = 0.0;
    for (final o in suits) {
      if (o == s) continue;
      final n = hand.where((c) => c.s == o).length;
      if (n == 0) shortage += 1.5;
      else if (n == 1) shortage += 0.75;
    }
    final hard = level == AiLevel.hard;
    return cs.length * (hard ? 3 : 2.5) +
        high +
        shortage +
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
  // One shared brain; levels differ by blunder rate.
  if (rand(100) < (level == AiLevel.medium ? 7 : 2)) return _pick(legal, rand);
  return v.trick.isEmpty ? _lead(v, level) : _follow(v, level);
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

Card _lead(PlayerView v, AiLevel level) {
  final hand = v.hand;
  final trump = v.trump;
  final nonTrump = hand.where((c) => c.s != trump).toList();
  final opp = [(v.seat + 1) % 4, (v.seat + 3) % 4];
  final trumpsOut = trump != null ? _unseen(v, trump).length : 0;
  bool oppVoid(Suit s) => opp.any((o) => _knownVoid(v, o, s));

  // 1) Cash a safe master: a sure trick and the lead again. (Only safe
  //    while no opponent is known void in its suit, else ruffed.)
  final masters = nonTrump
      .where((c) => _isMaster(v, c) && (trumpsOut == 0 || !oppVoid(c.s)))
      .toList();
  if (masters.isNotEmpty) return _highest(masters);

  final myTrumps =
      trump != null ? hand.where((c) => c.s == trump).toList() : <Card>[];
  if (trump != null && trumpsOut > 0 && myTrumps.isNotEmpty) {
    // 2) Ruling team with a long trump holding draws trump out.
    if (teamOf(v.seat) == teamOf(v.hakem) && myTrumps.length >= 4) {
      final top = _highest(myTrumps);
      return _isMaster(v, top) ? top : _lowest(myTrumps);
    }
    // 3) Master trump with length, late or when trumps are nearly
    //    out: take control of the hand.
    final top = _highest(myTrumps);
    if (myTrumps.length >= 3 &&
        _isMaster(v, top) &&
        (v.tricksWon[teamOf(v.seat)] >= 4 || trumpsOut <= 3)) {
      return top;
    }
  }

  if (nonTrump.isNotEmpty) {
    // 4) Establish our longest safe suit (no opponent void, so the
    //    trick cannot be ruffed for free): lead low from it to build
    //    winners. Prefer the strongest of the longest suits.
    final bySuit = suits
        .map((s) => nonTrump.where((c) => c.s == s).toList())
        .where((a) => a.isNotEmpty)
        .toList();
    final safe = bySuit.where((a) => !oppVoid(a[0].s)).toList();
    if (safe.isNotEmpty) {
      safe.sort((x, y) {
        final byLen = y.length.compareTo(x.length);
        return byLen != 0 ? byLen : _honorSum(y).compareTo(_honorSum(x));
      });
      return _lowest(safe[0]);
    }
    // Every non-trump suit is void in an opponent — cheapest concession.
    return _lowest(nonTrump);
  }
  // Only trump cards left: cash the boss if we have it, else probe low.
  return _highest(hand);
}

Card _follow(PlayerView v, AiLevel level) {
  final legal = v.legal;
  final leadSuit = v.trick[0].card.s;
  final winSeat = trickWinnerOf(v.trick, v.trump);
  final winCard = v.trick.firstWhere((p) => p.seat == winSeat).card;
  final myTeam = teamOf(v.seat);
  final partnerWinning = teamOf(winSeat) == myTeam;
  final last = v.trick.length == 3;
  bool beats(Card c) =>
      trickWinnerOf([...v.trick, PlayedCard(v.seat, c)], v.trump) == v.seat;
  final winners = legal.where(beats).toList();
  final hasLead = legal[0].s == leadSuit;
  final trickNo = v.tricksWon[0] + v.tricksWon[1] + 1;
  final decisive =
      v.tricksWon[myTeam] == 6 || v.tricksWon[1 - myTeam] == 6 || trickNo >= 12;

  if (partnerWinning) {
    if (level == AiLevel.hard &&
        !last &&
        !_isMaster(v, winCard) &&
        winCard.s != v.trump &&
        winCard.r < 11 &&
        v.tricksWon[1 - myTeam] >= 4) {
      // Partner's winner is fragile and opponents are scoring: secure
      // the trick with our master of the suit.
      final m = winners.where((c) => _isMaster(v, c)).toList();
      if (m.isNotEmpty) return _lowest(m);
    }
    return _discard(v, legal, hasLead);
  }
  if (winners.isNotEmpty) {
    if (level == AiLevel.hard && !last && hasLead && winners.length > 1) {
      // Third-hand-high: with opponents still to play, use a card
      // likely to hold the trick.
      final sure = winners.where((c) => _isMaster(v, c)).toList();
      if (sure.isNotEmpty) return _lowest(sure);
    }
    if (!hasLead && !decisive) {
      // Ruffing in is the only way to win — but don't burn the trump
      // ace on a cheap early trick while plenty of trumps are out.
      final cheapest = _lowest(winners);
      if (cheapest.r == 14 &&
          trickNo <= 9 &&
          v.trump != null &&
          _unseen(v, v.trump!).length > 2) {
        return _discard(v, legal, hasLead);
      }
    }
    return _lowest(winners);
  }
  return _discard(v, legal, hasLead);
}

Card _discard(PlayerView v, List<Card> legal, bool hasLead) {
  if (hasLead) return _lowest(legal);
  final nonTrump = legal.where((c) => c.s != v.trump).toList();
  if (nonTrump.isEmpty) return _lowest(legal);
  // Never throw a known winner away if anything else will do.
  final pool0 = nonTrump.where((c) => !_isMaster(v, c)).toList();
  final pool = pool0.isNotEmpty ? pool0 : nonTrump;
  // Shed from the longest remaining suit (building a void for ruffs).
  final bySuit = suits
      .map((s) => pool.where((c) => c.s == s).toList())
      .where((a) => a.isNotEmpty)
      .toList();
  bySuit.sort((a, b) => b.length.compareTo(a.length));
  return _lowest(bySuit[0]);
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

/// Tek-kart declaration: worth it when the lone trump is a real card.
/// [trumpRank] is the rank (2..14) of the seat's only trump, if known.
bool aiTekWants(AiLevel level, [int? trumpRank, Rng? rng]) {
  final rand = rng ?? _secureInt;
  if (level == AiLevel.easy) return rand(100) < 30;
  if (trumpRank == null) {
    return level == AiLevel.hard ? rand(100) < 85 : rand(100) < 65;
  }
  final p = level == AiLevel.hard
      ? (trumpRank >= 12 ? 95 : trumpRank == 11 ? 75 : trumpRank == 10 ? 50 : 25)
      : (trumpRank >= 12 ? 85 : trumpRank == 11 ? 55 : trumpRank == 10 ? 35 : 15);
  return rand(100) < p;
}

/// Partner's return card for tek-kart: weakest non-trump card.
Card aiTekCard(PlayerView v, AiLevel level, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  if (level == AiLevel.easy) return v.hand[rand(v.hand.length)];
  final nonTrump = v.hand.where((c) => c.s != v.trump).toList();
  return _lowest(nonTrump.isNotEmpty ? nonTrump : v.hand);
}
