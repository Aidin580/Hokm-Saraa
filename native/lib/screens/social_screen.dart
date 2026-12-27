import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide BackButton;

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

class _FriendRow {
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final int level;
  final bool online;
  final bool inMatch;

  const _FriendRow({
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    required this.level,
    required this.online,
    required this.inMatch,
  });

  factory _FriendRow.fromJson(Map<String, dynamic> j) => _FriendRow(
        publicId: (j['publicId'] as num?)?.toInt() ?? 0,
        username: '${j['username'] ?? ''}',
        avatar: '${j['avatar'] ?? 'av_cyrus'}',
        frame: '${j['frame'] ?? 'fr_basic'}',
        level: (j['level'] as num?)?.toInt() ?? 1,
        online: j['online'] == true,
        inMatch: j['inMatch'] == true,
      );
}

/// Friends (web Friends): add-by-ID panel, incoming requests, friends,
/// outgoing requests; polls every 8s.
class FriendsScreen extends StatefulWidget {
  final ApiClient api;
  final void Function(int publicId) onOpenProfile;
  final Future<void> Function(int lobbyId) onJoinLobby;

  FriendsScreen({
    super.key,
    required this.api,
    required this.onOpenProfile,
    required this.onJoinLobby,
  });

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _pidCtrl = NoComposingUnderlineController();
  List<_FriendRow>? _friends;
  List<_FriendRow> _incoming = [];
  List<_FriendRow> _outgoing = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(Duration(seconds: 8), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pidCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.friendsState();
      if (!mounted) return;
      List<_FriendRow> parse(dynamic v) => [
            for (final e in (v as List? ?? []))
              if (e is Map) _FriendRow.fromJson(Map<String, dynamic>.from(e)),
          ];
      setState(() {
        _friends = parse(r['friends']);
        _incoming = parse(r['incoming']);
        _outgoing = parse(r['outgoing']);
      });
    } catch (_) {}
  }

  Future<void> _act(String action, int publicId) async {
    try {
      await widget.api.friendAction(action, publicId);
      GameAudio.click();
      _load();
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
    } catch (_) {
      toastErr(errorFa('network'));
    }
  }

  Future<void> _sendRequest() async {
    final pid = int.tryParse(_pidCtrl.text) ?? 0;
    try {
      await widget.api.friendAction('request', pid);
      toastOk(s('friendSent'));
      _pidCtrl.clear();
      _load();
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
    } catch (_) {
      toastErr(errorFa('network'));
    }
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final smallBtnF = (sheetW * 0.031).clamp(10.5, 12.0);
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final friends = _friends;
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('friends'),
          onBack: () => safePop(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: EdgeInsets.all(12),
                decoration: panelDecoration(),
                child: Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                          controller: _pidCtrl,
                          enableSuggestions: false,
                          autocorrect: false,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: gameInputDecoration(s('friendId'),
                              padding: EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8)),
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    GameButton.gold(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      onPressed:
                          _pidCtrl.text.length >= 4 ? _sendRequest : null,
                      child: Text(s('sendRequest')),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 20),
              if (friends == null)
                Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Center(child: GameSpinner()),
                )
              else ...[
                if (_incoming.isNotEmpty) ...[
                  _sectionTitle(s('requests')),
                  for (final f in _incoming)
                    _row(f, [
                      GameButton.green(
                        onPressed: () => _act('accept', f.publicId),
                        padding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minHeight: 0,
                        fontSize: smallBtnF,
                        child: Text(s('accept')),
                      ),
                      SizedBox(width: 6),
                      GameButton.ghost(
                        onPressed: () => _act('reject', f.publicId),
                        padding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minHeight: 0,
                        fontSize: smallBtnF,
                        child: Text(s('reject')),
                      ),
                    ]),
                  SizedBox(height: 20),
                ],
                _sectionTitle(s('friends')),
                if (friends.isEmpty)
                  Container(
                    padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
                    decoration: BoxDecoration(
                      color: Color(0x33000000),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                        s('noFriends'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: bodyF, color: Color(0x8CFFFFFF))),
                  )
                else
                  for (final f in friends)
                    _row(f, [
                      GameButton.ghost(
                        onPressed: () => _act('remove', f.publicId),
                        padding: EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minHeight: 0,
                        fontSize: smallBtnF,
                        child: Text('✕'),
                      ),
                    ]),
                if (_outgoing.isNotEmpty) ...[
                  SizedBox(height: 20),
                  _sectionTitle(s('sent')),
                  for (final f in _outgoing)
                    _row(f, [
                      GameButton.ghost(
                        onPressed: () => _act('cancel', f.publicId),
                        padding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minHeight: 0,
                        fontSize: smallBtnF,
                        child: Text(s('cancelRequest')),
                      ),
                    ]),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Text(t,
            style: TextStyle(
                fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                    .clamp(12.0, 14.0),
                fontWeight: FontWeight.bold,
                color: GameColors.gold)),
      );

  Widget _row(_FriendRow f, List<Widget> actions) {
    // Continuous sizes tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final avS = (sheetW * 0.113).clamp(34.0, 44.0);
    final dotS = avS * 0.32;
    final nameF = (sheetW * 0.036).clamp(12.0, 14.0);
    final statF = (sheetW * 0.028).clamp(9.5, 11.0);
    return Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Container(
        padding: EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => widget.onOpenProfile(f.publicId),
                child: Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AvatarWidget(
                            avatar: f.avatar, frame: f.frame, size: avS),
                        PositionedDirectional(
                          bottom: -2,
                          end: -2,
                          child: Container(
                            width: dotS,
                            height: dotS,
                            decoration: BoxDecoration(
                              color: f.online
                                  ? Color(0xFF5FE39B)
                                  : Color(0x40FFFFFF),
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: Color(0xFF0E2A1F), width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: nameF,
                                  fontWeight: FontWeight.bold)),
                          Text(
                            sf('social_friend_status', [
                              f.inMatch
                                  ? s('in_match_short')
                                  : f.online
                                      ? s('online_short')
                                      : s('offline_short'),
                              faNum(f.level),
                            ]),
                            style: TextStyle(
                                fontSize: statF, color: Color(0x8CFFFFFF)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Notifications
// ---------------------------------------------------------------------------

class _Notif {
  final int id;
  final String category;
  final Map<String, dynamic> data;
  final bool read;
  final String at;

  const _Notif({
    required this.id,
    required this.category,
    required this.data,
    required this.read,
    required this.at,
  });
}

/// Notifications (web Notifications): unread gold rows, mark-all-read,
/// invite join button.
class NotificationsScreen extends StatefulWidget {
  final ApiClient api;
  final Future<void> Function(int lobbyId) onJoinLobby;
  final void Function(int publicId) onOpenProfile;

  NotificationsScreen({
    super.key,
    required this.api,
    required this.onJoinLobby,
    required this.onOpenProfile,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

const _notifIcons = <String, String>{
  'friend_request': '👋',
  'friend_online': '🟢',
  'invite': '🎴',
  'result': '🏁',
  'leaderboard': '🏆',
  'system': '⚠️',
  'announcement': '📣',
};

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<_Notif>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.notifications();
      if (!mounted) return;
      setState(() {
        _items = [
          for (final e in (r['items'] as List? ?? []))
            if (e is Map)
              _Notif(
                id: (e['id'] as num?)?.toInt() ?? 0,
                category: '${e['category'] ?? ''}',
                data: e['data'] is Map
                    ? Map<String, dynamic>.from(e['data'] as Map)
                    : const {},
                read: e['read'] == true,
                at: '${e['at'] ?? ''}',
              ),
        ];
      });
    } catch (_) {
      if (mounted) setState(() => _items = []);
    }
  }

  String _text(_Notif x) {
    final d = x.data;
    // Bidi-isolate the name (U+2066 FSI … U+2069 PDI): a Latin
    // username embedded in an RTL sentence must stay one chunk at
    // the sentence start — without isolation, boundary neutrals
    // (the colon/quotes in the casual invite wording) can drag it
    // to the wrong end and scramble the word order.
    final username = '\u2066${d['username'] ?? ''}\u2069';
    final from = '\u2066${d['from'] ?? ''}\u2069';
    final length = faNum((d['length'] as num?)?.toInt() ?? 0);
    final res = d['won'] == true ? s('won') : s('lost');
    final period = '${d['period'] ?? ''}';
    final rank = faNum((d['rank'] as num?)?.toInt() ?? 0);
    return switch (x.category) {
      'friend_request' => sf('friend_request_from', [username]),
      'friend_online' => sf('now_online', [username]),
      'invite' => sf('invite_to_table', [from, length]),
      'result' => sf('game_finished', [res]),
      'leaderboard' => sf('leaderboard_reward', [period, rank]),
      'system' => s('n_system'),
      'announcement' => s('n_announcement'),
      _ => s('notif_singular'),
    };
  }

  Future<void> _readAll() async {
    try {
      await widget.api.markAllNotifications();
    } catch (_) {}
    _load();
  }

  Future<void> _read(_Notif x) async {
    try {
      await widget.api.markNotification(x.id);
    } catch (_) {}
    _load();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final smallBtnF = (sheetW * 0.031).clamp(10.5, 12.0);
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final items = _items;
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('notifications'),
          onBack: () => safePop(context),
          right: GameButton.ghost(
            onPressed: _readAll,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minHeight: 0,
            fontSize: smallBtnF,
            child: Text(s('markAll')),
          ),
          child: items == null
              ? Center(child: GameSpinner())
              : items.isEmpty
                  ? Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: Text(s('noNotifs'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: bodyF, color: Color(0x80FFFFFF))),
                    )
                  : Column(
                      children: [
                        for (final x in items) ...[
                          FadeIn(child: _row(x)),
                          SizedBox(height: 8),
                        ],
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _row(_Notif x) {
    // Continuous sizes tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final icoF = (sheetW * 0.062).clamp(19.0, 24.0);
    final titleF = (sheetW * 0.036).clamp(12.0, 14.0);
    final dateF = (sheetW * 0.028).clamp(9.5, 11.0);
    final smallBtnF = (sheetW * 0.031).clamp(10.5, 12.0);
    return GestureDetector(
      onTap: () => _read(x),
      child: Container(
        padding: EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: x.read
              ? Color(0x33000000)
              : GameColors.gold.withAlpha(31), // gold/12
          borderRadius: BorderRadius.circular(16),
          border: x.read ? null : Border.all(color: GameColors.gold.withAlpha(102)),
        ),
        child: Row(
          children: [
            Text(_notifIcons[x.category] ?? '🔔',
                style: TextStyle(fontSize: icoF)),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_text(x),
                      style: TextStyle(
                          fontSize: titleF, fontWeight: FontWeight.bold)),
                  SizedBox(height: 2),
                  Text(
                    faDateTime(parseServerDate(x.at) ??
                        DateTime.now().toUtc()),
                    style: TextStyle(
                        fontSize: dateF, color: Color(0x73FFFFFF)),
                  ),
                ],
              ),
            ),
            if (x.category == 'invite' && !x.read)
              GameButton.gold(
                onPressed: () async {
                  final lobbyId =
                      (x.data['lobbyId'] as num?)?.toInt();
                  if (lobbyId != null) await widget.onJoinLobby(lobbyId);
                },
                padding: EdgeInsets.symmetric(
                    horizontal: 12, vertical: 6),
                minHeight: 0,
                fontSize: smallBtnF,
                child: Text(s('join')),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Leaderboard
// ---------------------------------------------------------------------------

class _BoardRow {
  final int rank;
  final int score;
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final int level;
  final bool isMe;
  final int? move;
  final bool isNew;

  const _BoardRow({
    required this.rank,
    required this.score,
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    required this.level,
    required this.isMe,
    this.move,
    this.isNew = false,
  });

  factory _BoardRow.fromJson(Map<String, dynamic> j) => _BoardRow(
        rank: (j['rank'] as num?)?.toInt() ?? 0,
        score: (j['score'] as num?)?.toInt() ?? 0,
        publicId: (j['publicId'] as num?)?.toInt() ?? 0,
        username: '${j['username'] ?? ''}',
        avatar: '${j['avatar'] ?? 'av_cyrus'}',
        frame: '${j['frame'] ?? 'fr_basic'}',
        level: (j['level'] as num?)?.toInt() ?? 1,
        isMe: j['isMe'] == true,
        move: j['move'] == null ? null : (j['move'] as num).toInt(),
        isNew: j['isNew'] == true,
      );
}

/// Leaderboard (web Leaderboard): custom full-height layout, category +
/// period segments, pinned own rank at the bottom.
class LeaderboardScreen extends StatefulWidget {
  final ApiClient api;
  final Me? me;
  final void Function(int publicId)? onOpenProfile;

  LeaderboardScreen({
    super.key,
    required this.api,
    this.me,
    this.onOpenProfile,
  });

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  String _cat = 'wins';
  String _kind = 'daily';
  List<_BoardRow>? _top;
  _BoardRow? _meRow;
  int _minMatches = 10;

  String get _key => '$_cat:$_kind';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = _key;
    try {
      final r = await widget.api.leaderboard(_cat, _kind);
      if (!mounted || key != _key) return;
      List<_BoardRow> parse(dynamic v) => [
            for (final e in (v as List? ?? []))
              if (e is Map) _BoardRow.fromJson(Map<String, dynamic>.from(e)),
          ];
      setState(() {
        _top = parse(r['top']);
        _meRow = r['me'] is Map
            ? _BoardRow.fromJson(Map<String, dynamic>.from(r['me'] as Map))
            : null;
        _minMatches = (r['minMatches'] as num?)?.toInt() ?? 10;
      });
    } catch (_) {
      if (!mounted || key != _key) return;
      setState(() {
        _top = [];
        _meRow = null;
      });
    }
  }

  String _val(_BoardRow r) =>
      _cat == 'winpct' ? sf('percent', [faNum(r.score)]) : faNum(r.score);

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final titleF = (sheetW * 0.051).clamp(16.0, 20.0);
    final smallF = (sheetW * 0.028).clamp(9.5, 11.0);
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final top = _top;
    return GameBackground(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 512),
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          BackButton(
                              onPressed: () =>
                                  safePop(context)),
                          SizedBox(width: 12),
                          Text(s('leaderboard'),
                              style: TextStyle(
                                  fontSize: titleF,
                                  fontWeight: FontWeight.w800,
                                  color: GameColors.textMain)),
                        ],
                      ),
                      SizedBox(height: 12),
                      Segmented<String>(
                        value: _cat,
                        options: [
                          ('wins', s('mostWins')),
                          ('winpct', s('winPct')),
                          ('wealth', s('wealth')),
                        ],
                        onChange: (v) {
                          setState(() {
                            _cat = v;
                            _top = null;
                            _meRow = null;
                          });
                          _load();
                        },
                      ),
                      SizedBox(height: 8),
                      Segmented<String>(
                        value: _kind,
                        options: [
                          ('daily', s('daily')),
                          ('weekly', s('weekly')),
                          ('lifetime', s('lifetime')),
                        ],
                        onChange: (v) {
                          setState(() {
                            _kind = v;
                            _top = null;
                            _meRow = null;
                          });
                          _load();
                        },
                      ),
                      SizedBox(height: 8),
                      Text(
                        _cat == 'winpct'
                            ? sf('min_matches', [faNum(_minMatches)])
                            : s('rewardsInfo'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: smallF, color: Color(0x80FFFFFF)),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: top == null
                      ? Center(child: GameSpinner())
                      : top.isEmpty
                          ? Padding(
                              padding: EdgeInsets.only(top: 32),
                              child: Text(s('noEntries'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: bodyF,
                                      color: Color(0x80FFFFFF))),
                            )
                          : ListView(
                              padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
                              children: [
                                for (final r in top) ...[
                                  _boardRow(r, _val(r),
                                      showCoin: _cat == 'wealth'),
                                  SizedBox(height: 8),
                                ],
                              ],
                            ),
                ),
                if (_meRow != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s('yourRank'),
                            style: TextStyle(
                                fontSize: smallF,
                                fontWeight: FontWeight.bold,
                                color: Color(0x99FFFFFF))),
                        SizedBox(height: 4),
                        _boardRow(_meRow!, _val(_meRow!),
                            pinned: true, showCoin: _cat == 'wealth'),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _boardRow(_BoardRow r, String val,
      {bool pinned = false, bool showCoin = false}) {
    // Continuous sizes tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final medalS = (sheetW * 0.082).clamp(26.0, 32.0);
    final avS = (sheetW * 0.103).clamp(32.0, 40.0);
    final nameF = (sheetW * 0.036).clamp(12.0, 14.0);
    final smallF = (sheetW * 0.028).clamp(9.5, 11.0);
    final moveF = (sheetW * 0.031).clamp(10.5, 12.0);
    final newF = (sheetW * 0.026).clamp(9.0, 10.0);
    const medals = ['🥇', '🥈', '🥉'];
    return GestureDetector(
      onTap: () {
        if (widget.onOpenProfile != null) {
          GameAudio.click();
          widget.onOpenProfile!(r.publicId);
        }
      },
      child: Container(
        padding: EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: r.isMe
              ? GameColors.gold.withAlpha(51)
              : Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
          border: r.isMe ? Border.all(color: GameColors.gold) : null,
          boxShadow: pinned
              ? [
                  BoxShadow(
                      color: Color(0x80000000),
                      blurRadius: 16,
                      offset: Offset(0, 8)),
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: medalS,
              height: medalS,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: r.rank <= 3 && r.rank >= 1
                    ? GameColors.gold
                    : Color(0x1AFFFFFF),
                shape: BoxShape.circle,
              ),
              child: Text(
                r.rank >= 1 && r.rank <= 3
                    ? medals[r.rank - 1]
                    : faNum(r.rank),
                style: TextStyle(
                  fontSize: medalS * 0.44,
                  fontWeight: FontWeight.w900,
                  color: r.rank <= 3
                      ? Color(0xFF2A1D00)
                      : Colors.white,
                ),
              ),
            ),
            SizedBox(width: 12),
            AvatarWidget(avatar: r.avatar, frame: r.frame, size: avS),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: nameF, fontWeight: FontWeight.bold)),
                  Text(sf('level_n', [faNum(r.level)]),
                      style: TextStyle(
                          fontSize: smallF, color: Color(0x80FFFFFF))),
                ],
              ),
            ),
            if (r.move != null && r.move != 0) ...[
              Text(
                '${r.move! > 0 ? '▲' : '▼'}${faNum(math.max(r.move!.abs(), 0))}',
                style: TextStyle(
                  fontSize: moveF,
                  fontWeight: FontWeight.bold,
                  color: r.move! > 0
                      ? Color(0xFF7BE0A8)
                      : Color(0xFFFF8F86),
                ),
              ),
              SizedBox(width: 8),
            ],
            if (r.isNew) ...[
              Text('NEW',
                  style: TextStyle(
                      fontSize: newF,
                      fontWeight: FontWeight.bold,
                      color: GameColors.linkBlue)),
              SizedBox(width: 8),
            ],
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(val,
                    style: TextStyle(
                        fontSize: nameF,
                        fontWeight: FontWeight.w900,
                        color: GameColors.gold)),
                if (showCoin) ...[
                  SizedBox(width: 4),
                  Coin(size: nameF),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
