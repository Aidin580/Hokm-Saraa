import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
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
                            color: Colors.redAccent, fontSize: 13)),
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
                // any gap), so show an animated filler with
                // rotating tips while the finding pill counts down.
                _SearchingFiller(),
                SizedBox(height: 16),
                Container(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: Color(0x4D000000),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GameSpinner(size: 20),
                      SizedBox(width: 12),
                      Text(sf('finding_players', [faNum(secs)]),
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: GameColors.gold)),
                    ],
                  ),
                ),
              ] else ...[
                Text(s('activeSeatsHint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF))),
                SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.05,
                  children: [
                    for (var seat = 0; seat < 4; seat++) _seatCard(seat),
                  ],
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
                  padding: EdgeInsets.all(16),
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
    return Container(
      padding: EdgeInsets.all(20),
      decoration: panelDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(s('inviteById'),
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: GameColors.gold)),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeInvite,
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Color(0x1AFFFFFF),
                    shape: BoxShape.circle,
                  ),
                  child: Text('✕',
                      style:
                          TextStyle(fontSize: 14, color: Colors.white70)),
                ),
              ),
            ],
          ),
          SizedBox(height: 12),
          Flexible(child: _inviteContent()),
        ],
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
          style: TextStyle(fontSize: 14, color: Color(0x99FFFFFF)));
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
            AvatarWidget(avatar: f.avatar, frame: f.frame, size: 40),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  Text(
                    f.inMatch
                        ? s('inMatch')
                        : f.online
                            ? s('online')
                            : s('offline'),
                    style: TextStyle(
                        fontSize: 11,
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
              fontSize: 12,
              child: Text(s('invite')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seatCard(int seat) {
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
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: myTeam ? Color(0xFF2A1D00) : Colors.white)),
      ),
    );

    Widget inner;
    if (m != null) {
      inner = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AvatarWidget(avatar: m.avatar, frame: m.frame, size: 56),
          SizedBox(height: 8),
          Text('${m.publicId == _hostPublicId ? '👑 ' : ''}${m.username}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.bold)),
          SizedBox(height: 4),
          Text(m.ready ? s('ready_mark') : s('notReady'),
              style: TextStyle(
                  fontSize: 12,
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
          constraints: BoxConstraints(minHeight: 132),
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
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: Color(0x4DFFFFFF), width: 2),
          ),
          child: Text('+',
              style: TextStyle(fontSize: 24, color: Color(0x66FFFFFF))),
        ),
        SizedBox(height: 8),
        Text(s('empty'),
            style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF))),
      ],
    );
    return GestureDetector(
      onTap: () => _act({'action': 'seat', 'seat': seat}),
      child: Opacity(
        opacity: 0.8,
        child: DashedFrame(
          radius: 18,
          child: Container(
            constraints: BoxConstraints(minHeight: 132),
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

/// Filler shown while a quick game is being found (~seconds):
/// three gently bobbing card backs and a carousel of Hokm tips,
/// so the wait never feels like an empty screen. Static when
/// the OS disables animations.
class _SearchingFiller extends StatefulWidget {
  const _SearchingFiller();

  @override
  State<_SearchingFiller> createState() => _SearchingFillerState();
}

class _SearchingFillerState extends State<_SearchingFiller>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _tipTimer;
  int _tip = 0;
  bool _started = false;

  static const _tipKeys = [
    'search_tip_1',
    'search_tip_2',
    'search_tip_3',
    'search_tip_4',
    'search_tip_5',
  ];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!MediaQuery.of(context).disableAnimations) {
      _ctrl.repeat(reverse: true);
      _tipTimer = Timer.periodic(const Duration(milliseconds: 3000), (_) {
        if (mounted) {
          setState(() => _tip = (_tip + 1) % _tipKeys.length);
        }
      });
    }
  }

  @override
  void dispose() {
    _tipTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Widget _miniBack(String glyph, Color glyphColor) {
    return Container(
      width: 46,
      height: 66,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7B2231), Color(0xFF45101D)],
        ),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: GameColors.gold, width: 1.4),
        boxShadow: const [
          BoxShadow(
              color: Color(0x80000000), blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Text(glyph,
          style: TextStyle(
              fontSize: 24, fontWeight: FontWeight.bold, color: glyphColor)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(height: 8),
        AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final dy = -8 * _ctrl.value;
            Widget fanCard(double angle, double dx, double baseDy, Widget c) {
              return Transform.translate(
                offset: Offset(dx, baseDy + dy),
                child: Transform.rotate(angle: angle, child: c),
              );
            }

            return SizedBox(
              height: 104,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  fanCard(-0.16, -42, 8, _miniBack('♥', Color(0xFFE8B4B8))),
                  fanCard(0.16, 42, 8, _miniBack('♦', Color(0xFFE8B4B8))),
                  fanCard(0, 0, 0, _miniBack('♠', GameColors.gold)),
                ],
              ),
            );
          },
        ),
        SizedBox(height: 18),
        Text(s('search_tip_title'),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: GameColors.gold,
                letterSpacing: 0.5)),
        SizedBox(height: 8),
        Container(
          height: 72,
          padding: EdgeInsets.symmetric(horizontal: 28),
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 420),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                        begin: const Offset(0, 0.18), end: Offset.zero)
                    .animate(anim),
                child: child,
              ),
            ),
            child: Text(
              s(_tipKeys[_tip]),
              key: ValueKey(_tip),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: const Color(0xE6FFFFFF)),
            ),
          ),
        ),
      ],
    );
  }
}
