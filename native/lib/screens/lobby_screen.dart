import 'dart:async';

import 'package:flutter/material.dart' hide Card;
import 'package:flip_card_plus/flip_card_plus.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import '../widgets/game_cards.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

class _Member {
  final int seat;
  final bool ready;
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final int level;

  const _Member({
    required this.seat,
    required this.ready,
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    required this.level,
  });

  factory _Member.fromJson(Map<String, dynamic> j) => _Member(
        seat: (j['seat'] as num?)?.toInt() ?? 0,
        ready: j['ready'] == true,
        publicId: (j['publicId'] as num?)?.toInt() ?? 0,
        username: '${j['username'] ?? ''}',
        avatar: '${j['avatar'] ?? 'av_cyrus'}',
        frame: '${j['frame'] ?? 'fr_basic'}',
        level: (j['level'] as num?)?.toInt() ?? 1,
      );
}

class _Friend {
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final bool online;
  final bool inMatch;

  const _Friend({
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    required this.online,
    required this.inMatch,
  });

  factory _Friend.fromJson(Map<String, dynamic> j) => _Friend(
        publicId: (j['publicId'] as num?)?.toInt() ?? 0,
        username: '${j['username'] ?? ''}',
        avatar: '${j['avatar'] ?? 'av_cyrus'}',
        frame: '${j['frame'] ?? 'fr_basic'}',
        online: j['online'] == true,
        inMatch: j['inMatch'] == true,
      );
}

/// Lobby (web Lobby.tsx): poll every 1.2s + 500ms countdown tick;
/// seat cards, ready toggle (private), host start, friend invites.
class LobbyScreen extends StatefulWidget {
  final ApiClient api;
  final Me? me;
  final AppConfig? cfg;
  final void Function(int matchId)? onJoinMatch;
  final void Function(int publicId)? onOpenProfile;

  LobbyScreen({
    super.key,
    required this.api,
    this.me,
    this.cfg,
    this.onJoinMatch,
    this.onOpenProfile,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  Map<String, dynamic>? _lobby;
  List<_Member> _members = [];
  int _length = 3;
  bool _isPublic = true;
  bool _isHost = false;
  int _fee = 100;
  int? _hostPublicId;
  int? _searchUntil;
  int _mySeat = -1;
  int _skew = 0;
  bool _navigated = false;
  bool _loading = false;
  int _loadFails = 0;
  Timer? _poll;
  Timer? _tick;
  int _nowMs = DateTime.now().millisecondsSinceEpoch;
  int? _myCoins;
  // In-place invite panel (same page, no route push): opens instantly
  // with a spinner while friends load in the same page, then rows
  // fade/slide in staggered; close animates back out in place.
  bool _inviteOpen = false;
  bool _inviteClosing = false;
  bool _inviteLoading = false;
  List<_Friend> _inviteFriends = [];
  int _inviteGen = 0;
  Timer? _inviteCloseTimer;

  @override
  void initState() {
    super.initState();
    _myCoins = widget.me?.coins;
    _refreshCoins();
    _load();
    _poll = Timer.periodic(Duration(milliseconds: 1200), (_) => _load());
    _tick = Timer.periodic(Duration(milliseconds: 500), (_) {
      if (mounted) {
        setState(() => _nowMs = DateTime.now().millisecondsSinceEpoch);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    _inviteCloseTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshCoins() async {
    try {
      final r = await widget.api.fetchMe();
      if (!mounted) return;
      setState(() => _myCoins = r.me.coins);
    } catch (_) {
      // Header chip keeps the passed-in balance (or fee fallback).
    }
  }

  Future<void> _load() async {
    if (_navigated || _loading) return;
    _loading = true;
    try {
      final r = await widget.api.lobbyState();
      if (!mounted || _navigated) return;
      final activeMatchId = (r['activeMatchId'] as num?)?.toInt();
      final lb = r['lobby'] as Map?;
      if (activeMatchId != null) {
        _navigated = true;
        widget.onJoinMatch?.call(activeMatchId);
        return;
      }
      if (lb == null) {
        _navigated = true;
        if (mounted) safePop(context);
        return;
      }
      final m = Map<String, dynamic>.from(lb);
      final serverNow = (m['serverNow'] as num?)?.toInt();
      setState(() {
        _lobby = m;
        _length = (m['length'] as num?)?.toInt() ?? 3;
        _isPublic = m['isPublic'] == true;
        _isHost = m['isHost'] == true;
        _fee = (m['fee'] as num?)?.toInt() ?? 100;
        _hostPublicId = (m['hostPublicId'] as num?)?.toInt();
        _searchUntil = (m['searchUntil'] as num?)?.toInt();
        _mySeat = (m['mySeat'] as num?)?.toInt() ?? -1;
        _loadFails = 0;
        if (serverNow != null) {
          _skew = serverNow - DateTime.now().millisecondsSinceEpoch;
        }
        _members = [
          for (final e in (m['members'] as List? ?? []))
            if (e is Map) _Member.fromJson(Map<String, dynamic>.from(e)),
        ];
      });
    } catch (_) {
      // retry next poll; after repeated failures the bare spinner
      // gives way to an explicit error + retry (never spin forever)
      if (mounted) setState(() => _loadFails++);
    } finally {
      _loading = false;
    }
  }

  Future<void> _act(Map<String, dynamic> body) async {
    try {
      final r = await widget.api.lobbyAction(body);
      if (!mounted) return;
      final matchId = (r['matchId'] as num?)?.toInt();
      if (matchId != null) {
        _navigated = true;
        widget.onJoinMatch?.call(matchId);
      } else {
        _load();
      }
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) toastErr(errorFa(e.code));
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
  }

  Future<void> _back() async {
    _navigated = true;
    try {
      await widget.api.lobbyAction({'action': 'leave'});
    } catch (_) {}
    if (mounted) safePop(context);
  }

  void _invite() {
    // Friend invites only belong to private tables; a quick-game
    // (public matchmaking) lobby never shows the invite entry.
    if (_isPublic || _inviteOpen) return;
    _inviteCloseTimer?.cancel();
    final gen = ++_inviteGen;
    setState(() {
      _inviteOpen = true;
      _inviteClosing = false;
      _inviteLoading = true;
      _inviteFriends = [];
    });
    _loadInviteFriends(gen);
  }

  Future<void> _loadInviteFriends(int gen) async {
    try {
      final r = await widget.api.friendsState();
      if (!mounted || gen != _inviteGen || !_inviteOpen) return;
      setState(() {
        _inviteFriends = [
          for (final e in (r['friends'] as List? ?? []))
            if (e is Map) _Friend.fromJson(Map<String, dynamic>.from(e)),
        ];
        _inviteLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || gen != _inviteGen) return;
      _inviteGen++;
      setState(() {
        _inviteOpen = false;
        _inviteLoading = false;
      });
      toastErr(errorFa(e.code));
    } catch (_) {
      if (!mounted || gen != _inviteGen) return;
      _inviteGen++;
      setState(() {
        _inviteOpen = false;
        _inviteLoading = false;
      });
      toastErr(errorFa('network'));
    }
  }

  void _closeInvite() {
    if (!_inviteOpen || _inviteClosing) return;
    _inviteGen++;
    setState(() {
      _inviteClosing = true;
      _inviteLoading = false;
    });
    _inviteCloseTimer?.cancel();
    _inviteCloseTimer = Timer(Duration(milliseconds: 220), () {
      if (!mounted) return;
      setState(() {
        _inviteOpen = false;
        _inviteClosing = false;
      });
    });
  }

  Future<void> _sendInvite(_Friend f) async {
    try {
      await widget.api.lobbyAction({
        'action': 'invite',
        'publicId': f.publicId,
      });
      if (!mounted) return;
      toastOk(s('invited'));
    } on ApiException catch (e) {
      if (mounted) toastErr(errorFa(e.code));
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    if (_lobby == null) {
      return GameBackground(
        child: Center(
          child: _loadFails >= 2
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errorFa('network'),
                        style: TextStyle(
                            color: Colors.redAccent,
                            fontSize: (MediaQuery.sizeOf(context).width * 0.033)
                                .clamp(11.0, 13.0))),
                    SizedBox(height: 14),
                    GameButton(
                      onPressed: () {
                        _loadFails = 0;
                        _load();
                      },
                      child: Text(s('retry')),
                    ),
                  ],
                )
              : GameSpinner(),
        ),
      );
    }
    final mine = _members.where((m) => m.seat == _mySeat).toList();
    final myMember = mine.isEmpty ? null : mine.first;
    final allReady = _members.isNotEmpty &&
        _members.every((m) => m.ready);
    final secs = _searchUntil == null
        ? null
        : ((_searchUntil! - (_nowMs + _skew)) / 1000).ceil().clamp(0, 9999);

    return PopScope(
      canPop: !_inviteOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeInvite();
      },
      child: GameBackground(
        child: Stack(
          children: [
            SafeArea(
              child: ScreenScaffold(
          title: sf('lobby_hands', [faNum(_length)]),
          onBack: _back,
          // Header chip is the player's own balance, not the table fee.
          right: CoinsChip(coins: _myCoins ?? _fee),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (secs != null) ...[
                // Quick-game search: the seat grid is pointless
                // here (a match lands within seconds and bots fill
                // any gap). Center-screen: the trump ace flips
                // (flip_card_plus, BSD-3) while the pill below
                // counts down the search.
                SizedBox(
                    height: MediaQuery.of(context).size.height * 0.30),
                const Center(child: _SearchingCardFlip()),
                SizedBox(height: 26),
                Container(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: Color(0x4D000000),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GameSpinner(
                          size: (MediaQuery.sizeOf(context).width * 0.051)
                              .clamp(16.0, 20.0)),
                      SizedBox(width: 12),
                      Text(sf('finding_players', [faNum(secs)]),
                          style: TextStyle(
                              fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                                  .clamp(12.0, 14.0),
                              fontWeight: FontWeight.bold,
                              color: GameColors.gold)),
                    ],
                  ),
                ),
              ] else ...[
                Text(s('activeSeatsHint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: (MediaQuery.sizeOf(context).width * 0.031)
                            .clamp(10.5, 12.0),
                        color: Color(0x99FFFFFF))),
                SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    // Cell height = the old aspect height, but never
                    // below the seat content's minimum scaled by the
                    // effective font scale — narrow freeform windows
                    // would otherwise squash the cards under it.
                    final tsF = MediaQuery.textScalerOf(context)
                        .scale(1)
                        .clamp(1.0, 1.8)
                        .toDouble();
                    final cellW = (constraints.maxWidth - 12) / 2;
                    final byAspect = cellW / 1.05;
                    final minExt = 136 * tsF;
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: NeverScrollableScrollPhysics(),
                      gridDelegate:
                          SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        mainAxisExtent:
                            byAspect > minExt ? byAspect : minExt,
                      ),
                      itemCount: 4,
                      itemBuilder: (context, i) => _seatCard(i),
                    );
                  },
                ),
              ],
              SizedBox(height: 16),
              if (!_isPublic && myMember != null)
                GameButton.green(
                  expand: true,
                  onPressed: () =>
                      _act({'action': 'ready', 'ready': !myMember.ready}),
                  child: Text(myMember.ready ? s('notReady') : s('readyMsg')),
                ),
              if (_isHost && _searchUntil == null) ...[
                if (!_isPublic && myMember != null)
                  SizedBox(height: 12),
                GameButton.gold(
                  expand: true,
                  onPressed: allReady ? () => _act({'action': 'start'}) : null,
                  child: Text(_members.length == 4
                      ? s('start')
                      : s('start_fill')),
                ),
              ],
              if (!_isPublic) ...[
                SizedBox(height: 12),
                GameButton.ghost(
                  expand: true,
                  onPressed: _invite,
                  child: Text(s('invite_friend')),
                ),
              ],
            ],
          ),
              ),
            ),
            if (_inviteOpen) _inviteOverlay(),
          ],
        ),
      ),
    );
  }

  /// Invite panel overlaid on the lobby page itself (not a pushed
  /// page or popped modal): the lobby stays behind a slight dim,
  /// the panel slides/fades up in place, shows its spinner while
  /// the friend list loads in the same page, then each friend row
  /// cascades in. Close (barrier, X, or system back) reverses it.
  Widget _inviteOverlay() {
    final mq = MediaQuery.of(context);
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: _inviteClosing ? 0 : 1),
        duration: Duration(milliseconds: _inviteClosing ? 220 : 260),
        curve: Curves.easeOut,
        builder: (context, t, child) {
          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeInvite,
                  child: ColoredBox(
                      color: Color.fromRGBO(0, 0, 0, 0.45 * t)),
                ),
              ),
              Align(
                alignment: Alignment.center,
                child: Padding(
                  padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.041)
                .clamp(11.0, 16.0)),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 448,
                      maxHeight: mq.size.height * 0.78,
                    ),
                    child: Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, 36 * (1 - t)),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        child: _invitePanel(),
      ),
    );
  }

  Widget _invitePanel() {
    // Fixed standard height: the loading spinner and the loaded
    // list occupy the SAME box (longer lists scroll inside it),
    // so the panel never resizes when friends arrive. (Before:
    // the loading Center expanded to the 0.78 cap and the panel
    // visibly shrank once loaded.)
    final sh = MediaQuery.of(context).size.height;
    final h = sh * 0.72 > 560 ? 560.0 : sh * 0.72;
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final invTitleF = (sheetW * 0.046).clamp(15.0, 18.0);
    final closeS = (sheetW * 0.082).clamp(26.0, 32.0);
    return SizedBox(
      height: h,
      child: Container(
        padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
        decoration: panelDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(s('inviteById'),
                      style: TextStyle(
                          fontSize: invTitleF,
                          fontWeight: FontWeight.w800,
                          color: GameColors.gold)),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeInvite,
                  child: Container(
                    width: closeS,
                    height: closeS,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Color(0x1AFFFFFF),
                      shape: BoxShape.circle,
                    ),
                    child: Text('✕',
                        style: TextStyle(
                            fontSize: closeS * 0.44, color: Colors.white70)),
                  ),
                ),
              ],
            ),
            SizedBox(height: 12),
            Expanded(child: _inviteContent()),
          ],
        ),
      ),
    );
  }

  Widget _inviteContent() {
    if (_inviteLoading) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: GameSpinner()),
      );
    }
    if (_inviteFriends.isEmpty) {
      return Text(s('noFriends'),
          style: TextStyle(
              fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                  .clamp(12.0, 14.0),
              color: Color(0x99FFFFFF)));
    }
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _inviteFriends.length; i++) ...[
            _inviteRow(_inviteFriends[i], i),
            SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _inviteRow(_Friend f, int index) {
    // Continuous sizes tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final avS = (sheetW * 0.103).clamp(32.0, 40.0);
    final nameF = (sheetW * 0.036).clamp(12.0, 14.0);
    final statF = (sheetW * 0.028).clamp(9.5, 11.0);
    final btnF = (sheetW * 0.031).clamp(10.5, 12.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 260 + index * 70),
      curve: Curves.easeOut,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
            offset: Offset(0, 18 * (1 - t)), child: child),
      ),
      child: Container(
        padding: EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Color(0x40000000),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            AvatarWidget(avatar: f.avatar, frame: f.frame, size: avS),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: nameF, fontWeight: FontWeight.bold)),
                  Text(
                    f.inMatch
                        ? s('inMatch')
                        : f.online
                            ? s('online')
                            : s('offline'),
                    style: TextStyle(
                        fontSize: statF,
                        color: f.online
                            ? Color(0xFF7BE0A8)
                            : Color(0x66FFFFFF)),
                  ),
                ],
              ),
            ),
            GameButton.gold(
              onPressed: (!f.online || f.inMatch)
                  ? null
                  : () => _sendInvite(f),
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minHeight: 0,
              fontSize: btnF,
              child: Text(s('invite')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seatCard(int seat) {
    // Seat avatar/card sizes derive from the cell width (continuous
    // fractions — seats shrink smoothly in narrow windows).
    final cellW = (MediaQuery.sizeOf(context).width - 44) / 2;
    final avSize = (cellW * 0.42).clamp(38.0, 56.0);
    final cardMinH = (cellW * 1.05).clamp(100.0, 132.0);
    final matches = _members.where((m) => m.seat == seat).toList();
    final m = matches.isEmpty ? null : matches.first;
    final myTeam = seat % 2 == _mySeat % 2;
    final pill = PositionedDirectional(
      top: 8,
      start: 8,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: myTeam ? GameColors.gold : Color(0x26FFFFFF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(myTeam ? s('yourTeam') : s('theirTeam'),
            style: TextStyle(
                fontSize: (cellW * 0.075).clamp(8.5, 10.0),
                fontWeight: FontWeight.bold,
                color: myTeam ? Color(0xFF2A1D00) : Colors.white)),
      ),
    );

    Widget inner;
    if (m != null) {
      inner = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AvatarWidget(avatar: m.avatar, frame: m.frame, size: avSize),
          SizedBox(height: 8),
          Text('${m.publicId == _hostPublicId ? '👑 ' : ''}${m.username}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: (cellW * 0.105).clamp(12.0, 14.0),
                  fontWeight: FontWeight.bold)),
          SizedBox(height: 4),
          Text(m.ready ? s('ready_mark') : s('notReady'),
              style: TextStyle(
                  fontSize: (cellW * 0.09).clamp(10.5, 12.0),
                  fontWeight: FontWeight.bold,
                  color: m.ready
                      ? Color(0xFF7BE0A8)
                      : Color(0x80FFFFFF))),
        ],
      );
      return GestureDetector(
        onTap: () {
          if (m.publicId > 0) widget.onOpenProfile?.call(m.publicId);
        },
        child: Container(
          constraints: BoxConstraints(minHeight: cardMinH),
          padding: EdgeInsets.all(12),
          decoration: panelDecoration(highlighted: m.seat == _mySeat),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              pill,
              Center(child: inner),
            ],
          ),
        ),
      );
    }
    inner = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: avSize,
          height: avSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: Color(0x4DFFFFFF), width: 2),
          ),
          child: Text('+',
              style: TextStyle(
                  fontSize: avSize * 0.43, color: Color(0x66FFFFFF))),
        ),
        SizedBox(height: 8),
        Text(s('empty'),
            style: TextStyle(
                fontSize: (cellW * 0.09).clamp(10.5, 12.0),
                color: Color(0x99FFFFFF))),
      ],
    );
    return GestureDetector(
      onTap: () => _act({'action': 'seat', 'seat': seat}),
      child: Opacity(
        opacity: 0.8,
        child: DashedFrame(
          radius: 18,
          child: Container(
            constraints: BoxConstraints(minHeight: cardMinH),
            padding: EdgeInsets.all(12),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                pill,
                Center(child: inner),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick-search centerpiece: the trump ace flips back and forth
/// (flip_card_plus, BSD-3-Clause — github.com/Itsxhadi/flip_card_plus).
/// Static card back when OS animations are disabled.
class _SearchingCardFlip extends StatefulWidget {
  const _SearchingCardFlip();

  @override
  State<_SearchingCardFlip> createState() => _SearchingCardFlipState();
}

class _SearchingCardFlipState extends State<_SearchingCardFlip> {
  final FlipCardPlusController _ctrl = FlipCardPlusController();
  Timer? _timer;
  bool _started = false;

  // Scales down on short windows instead of staying full-size
  // and forcing the page to scroll (height-proportional sizing,
  // same rule as the home hero block).
  double get _w {
    final wByH = MediaQuery.sizeOf(context).height * 0.16;
    return wByH < 112.0 ? wByH : 112.0;
  }

  double get _h => _w * (160.0 / 112.0);

  Widget _back() {
    return SizedBox(
      width: _w,
      height: _h,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          'assets/cardbacks/cb_classic.webp',
          width: _w,
          height: _h,
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!MediaQuery.of(context).disableAnimations) {
      _timer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
        if (mounted) _ctrl.flip();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return _back();
    return FlipCardPlus(
      controller: _ctrl,
      fill: Fill.back,
      direction: Axis.horizontal,
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeInOutCubic,
      front: SizedBox(
        width: _w,
        height: _h,
        child: CardFace(card: const Card(Suit.s, 14), w: _w, isTrump: true),
      ),
      back: _back(),
    );
  }
}

