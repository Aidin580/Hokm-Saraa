import 'dart:math';

/// Hokm rules engine — Dart port of src/lib/hokm/engine.ts (pure logic,
/// no I/O). Seats 0..3, play order is seat -> seat+1. Teams: seat % 2
/// (partners sit opposite: 0&2, 1&3).

enum Suit { s, h, d, c }

extension SuitX on Suit {
  String get symbol => switch (this) {
        Suit.s => '♠',
        Suit.h => '♥',
        Suit.d => '♦',
        Suit.c => '♣',
      };
  String get letter => name.toUpperCase();
  bool get isRed => this == Suit.h || this == Suit.d;
}

const suits = <Suit>[Suit.s, Suit.h, Suit.d, Suit.c];

class Card {
  final Suit s;
  final int r; // 2..14 (14 = Ace)

  const Card(this.s, this.r);

  String get id => '${s.letter}$r';

  static Card? tryParse(String id) {
    final m = RegExp(r'^([SHDC])(\d{1,2})$').firstMatch(id);
    if (m == null) return null;
    final r = int.parse(m.group(2)!);
    if (r < 2 || r > 14) return null;
    final suit = suits.firstWhere((x) => x.letter == m.group(1));
    return Card(suit, r);
  }

  @override
  bool operator ==(Object other) =>
      other is Card && other.s == s && other.r == r;

  @override
  int get hashCode => Object.hash(s, r);

  @override
  String toString() => id;
}

bool sameCard(Card a, Card b) => a.s == b.s && a.r == b.r;
int teamOf(int seat) => seat % 2;
int nextSeat(int seat) => (seat + 1) % 4;

/// Uniform integer in [0, n).
typedef Rng = int Function(int n);

final _secure = Random.secure();
int _secureInt(int n) => n <= 1 ? 0 : _secure.nextInt(n);

int targetFor(int len) => (len / 2).ceil();

List<Card> newDeck() => [
      for (final s in suits)
        for (var r = 2; r <= 14; r++) Card(s, r),
    ];

List<T> shuffled<T>(List<T> arr, Rng rng) {
  final a = List<T>.from(arr);
  for (var i = a.length - 1; i > 0; i--) {
    final j = rng(i + 1);
    final t = a[i];
    a[i] = a[j];
    a[j] = t;
  }
  return a;
}

enum Phase { trump, play, trickDone, handDone, matchDone }

class PlayedCard {
  final int seat;
  final Card card;
  const PlayedCard(this.seat, this.card);
}

class HistoryEntry extends PlayedCard {
  final Suit lead;
  const HistoryEntry(super.seat, super.card, this.lead);
}

class HandResult {
  final int handNo;
  final int winnerTeam;
  final List<int> tricks; // [team0, team1]
  final bool hakemTeamWon;
  const HandResult({
    required this.handNo,
    required this.winnerTeam,
    required this.tricks,
    required this.hakemTeamWon,
  });
}

class LastTrick {
  final List<PlayedCard> cards;
  final int winner;
  const LastTrick(this.cards, this.winner);
}

class GameError implements Exception {
  final String message;
  const GameError(this.message);
  @override
  String toString() => 'GameError($message)';
}

class GameState {
  int handsLength;
  int target; // legacy threshold (matches always play full handsLength)
  Phase phase;
  int hakem;
  Suit? trump;
  List<List<Card>> hands; // local only (offline)
  List<Card> stock;
  List<PlayedCard> trick;
  int leader;
  int turn; // -1 when nobody can act
  List<int> tricksWon; // [team0, team1]
  List<int> handsWon;
  int handNo;
  List<HistoryEntry> history;
  LastTrick? lastTrick;
  int? trickWinner;
  List<PlayedCard>? hakemReveal;
  HandResult? handResult;
  int? winnerTeam;
  int seq;

  GameState({
    required this.handsLength,
    required this.target,
    required this.phase,
    required this.hakem,
    required this.hands,
    required this.stock,
    required this.trick,
    required this.leader,
    required this.turn,
    required this.tricksWon,
    required this.handsWon,
    required this.handNo,
    required this.history,
    this.trump,
    this.lastTrick,
    this.trickWinner,
    this.hakemReveal,
    this.handResult,
    this.winnerTeam,
    this.seq = 0,
  });
}

List<Card> _sortHand(List<Card> h) {
  final out = List<Card>.from(h);
  out.sort((a, b) {
    final bySuit = a.s.index.compareTo(b.s.index);
    return bySuit != 0 ? bySuit : b.r.compareTo(a.r);
  });
  return out;
}

GameState createGame(int handsLength, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  // Hakem determination: deal face-up one at a time until someone gets an Ace.
  final deck = shuffled(newDeck(), rand);
  final reveal = <PlayedCard>[];
  var seat = rand(4);
  var hakem = seat;
  for (final card in deck) {
    reveal.add(PlayedCard(seat, card));
    if (card.r == 14) {
      hakem = seat;
      break;
    }
    seat = nextSeat(seat);
  }
  final st = GameState(
    handsLength: handsLength,
    target: targetFor(handsLength),
    phase: Phase.trump,
    hakem: hakem,
    hands: [[], [], [], []],
    stock: [],
    trick: [],
    leader: hakem,
    turn: hakem,
    tricksWon: [0, 0],
    handsWon: [0, 0],
    handNo: 1,
    history: [],
    hakemReveal: reveal,
  );
  startHand(st, rand);
  return st;
}

/// Collect all cards, reshuffle, deal first five to Hakem.
void startHand(GameState st, [Rng? rng]) {
  final rand = rng ?? _secureInt;
  final deck = shuffled(newDeck(), rand);
  st.hands = [[], [], [], []];
  st.hands[st.hakem] = _sortHand(deck.sublist(0, 5));
  st.stock = deck.sublist(5);
  st.trump = null;
  st.trick = [];
  st.tricksWon = [0, 0];
  st.history = [];
  st.phase = Phase.trump;
  st.handResult = null;
  st.lastTrick = null;
  st.trickWinner = null;
  st.leader = st.hakem;
  st.turn = st.hakem;
  st.seq++;
}

void chooseTrump(GameState st, int seat, Suit suit) {
  if (st.phase != Phase.trump) throw const GameError('not_trump_phase');
  if (seat != st.hakem) throw const GameError('not_hakem');
  var stock = List<Card>.from(st.stock);
  st.hands[st.hakem].addAll(stock.sublist(0, 8));
  stock = stock.sublist(8);
  for (var i = 1; i < 4; i++) {
    st.hands[(st.hakem + i) % 4] = stock.sublist(0, 13);
    stock = stock.sublist(13);
  }
  st.stock = [];
  st.hands = st.hands.map(_sortHand).toList();
  st.trump = suit;
  st.phase = Phase.play;
  st.leader = st.hakem;
  st.turn = st.hakem;
  st.seq++;
}

List<Card> legalCards(GameState st, int seat) {
  final hand = st.hands[seat];
  if (st.phase != Phase.play || st.turn != seat) return [];
  if (st.trick.isEmpty) return List<Card>.from(hand);
  final lead = st.trick[0].card.s;
  final follow = hand.where((c) => c.s == lead).toList();
  return follow.isNotEmpty ? follow : List<Card>.from(hand);
}

int trickWinnerOf(List<PlayedCard> trick, Suit? trump) {
  final lead = trick[0].card.s;
  var best = trick[0];
  for (final p in trick.sublist(1)) {
    final bt = best.card.s == trump;
    final pt = p.card.s == trump;
    if (pt && !bt) {
      best = p;
    } else if (pt && bt) {
      if (p.card.r > best.card.r) best = p;
    } else if (!pt &&
        !bt &&
        p.card.s == lead &&
        best.card.s == lead &&
        p.card.r > best.card.r) {
      best = p;
    }
  }
  return best.seat;
}

void playCard(GameState st, int seat, Card card) {
  if (st.phase != Phase.play) throw const GameError('not_play_phase');
  if (st.turn != seat) throw const GameError('not_your_turn');
  final idx = st.hands[seat].indexWhere((c) => sameCard(c, card));
  if (idx < 0) throw const GameError('card_not_in_hand');
  if (!legalCards(st, seat).any((c) => sameCard(c, card))) {
    throw const GameError('must_follow_suit');
  }
  final c = st.hands[seat].removeAt(idx);
  final lead = st.trick.isNotEmpty ? st.trick[0].card.s : c.s;
  st.trick.add(PlayedCard(seat, c));
  st.history.add(HistoryEntry(seat, c, lead));
  if (st.trick.length == 4) {
    st.trickWinner = trickWinnerOf(st.trick, st.trump);
    st.phase = Phase.trickDone;
    st.turn = -1;
  } else {
    st.turn = nextSeat(seat);
  }
  st.seq++;
}

/// Called after the trick has been displayed; collects it and advances.
void resolveTrick(GameState st) {
  if (st.phase != Phase.trickDone || st.trickWinner == null) {
    throw const GameError('no_trick');
  }
  final w = st.trickWinner!;
  st.tricksWon[teamOf(w)]++;
  st.lastTrick = LastTrick(List<PlayedCard>.from(st.trick), w);
  st.trick = [];
  st.trickWinner = null;
  st.seq++;
  if (st.tricksWon[0] >= 7 || st.tricksWon[1] >= 7) {
    final winner = st.tricksWon[0] >= 7 ? 0 : 1;
    st.handsWon[winner]++;
    st.handResult = HandResult(
      handNo: st.handNo,
      winnerTeam: winner,
      tricks: [st.tricksWon[0], st.tricksWon[1]],
      hakemTeamWon: winner == teamOf(st.hakem),
    );
    st.turn = -1;
    // Always play the full length: reaching the target early no
    // longer ends the match; winner is whoever took more hands.
    if (st.handNo >= st.handsLength) {
      st.phase = Phase.matchDone;
      st.winnerTeam = st.handsWon[0] > st.handsWon[1] ? 0 : 1;
    } else {
      st.phase = Phase.handDone;
    }
  } else {
    st.phase = Phase.play;
    st.leader = w;
    st.turn = w;
  }
}

/// Hakem stays if his team won; otherwise passes to the next seat.
void nextHand(GameState st, [Rng? rng]) {
  if (st.phase != Phase.handDone || st.handResult == null) {
    throw const GameError('hand_not_done');
  }
  if (!st.handResult!.hakemTeamWon) st.hakem = nextSeat(st.hakem);
  st.hakemReveal = null;
  st.handNo++;
  startHand(st, rng);
}

// ---------------------------------------------------------------------------
// Per-player view: the ONLY thing given to an AI (mirrors engine.ts).
// ---------------------------------------------------------------------------
class PlayerView {
  final int seat;
  final int handsLength;
  final int target;
  final Phase phase;
  final int hakem;
  final Suit? trump;
  final List<Card> hand;
  final List<int> handCounts;
  final List<Card> legal;
  final List<PlayedCard> trick;
  final int turn;
  final int leader;
  final List<int> tricksWon;
  final List<int> handsWon;
  final int handNo;
  final List<HistoryEntry> history;
  final LastTrick? lastTrick;
  final int? trickWinner;
  final List<PlayedCard>? hakemReveal;
  final HandResult? handResult;
  final int? winnerTeam;
  final int seq;

  const PlayerView({
    required this.seat,
    required this.handsLength,
    required this.target,
    required this.phase,
    required this.hakem,
    required this.hand,
    required this.handCounts,
    required this.legal,
    required this.trick,
    required this.turn,
    required this.leader,
    required this.tricksWon,
    required this.handsWon,
    required this.handNo,
    required this.history,
    required this.seq,
    this.trump,
    this.lastTrick,
    this.trickWinner,
    this.hakemReveal,
    this.handResult,
    this.winnerTeam,
  });
}

PlayerView viewFor(GameState st, int seat) {
  return PlayerView(
    seat: seat,
    handsLength: st.handsLength,
    target: st.target,
    phase: st.phase,
    hakem: st.hakem,
    trump: st.trump,
    hand: List<Card>.from(st.hands[seat]),
    handCounts: st.hands.map((h) => h.length).toList(),
    legal: legalCards(st, seat),
    trick: List<PlayedCard>.from(st.trick),
    turn: st.turn,
    leader: st.leader,
    tricksWon: List<int>.from(st.tricksWon),
    handsWon: List<int>.from(st.handsWon),
    handNo: st.handNo,
    history: List<HistoryEntry>.from(st.history),
    lastTrick: st.lastTrick,
    trickWinner: st.trickWinner,
    hakemReveal: st.hakemReveal,
    handResult: st.handResult,
    winnerTeam: st.winnerTeam,
    seq: st.seq,
  );
}
