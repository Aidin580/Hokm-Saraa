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

  const FriendsScreen({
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
  List<_FriendRow> _incoming = const [];
  List<_FriendRow> _outgoing = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load());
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
            for (final e in (v as List? ?? const []))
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
      toastOk('درخواست ارسال شد');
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
    final friends = _friends;
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: 'دوستان',
          onBack: () => Navigator.of(context).pop(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: panelDecoration(),
                child: Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                          controller: _pidCtrl,
                          enableSuggestions: false,
                          autocorrect: false,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: gameInputDecoration('شناسه عددی دوست',
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GameButton.gold(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      onPressed:
                          _pidCtrl.text.length >= 4 ? _sendRequest : null,
                      child: const Text('ارسال درخواست'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (friends == null)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Center(child: GameSpinner()),
                )
              else ...[
                if (_incoming.isNotEmpty) ...[
                  _sectionTitle('درخواست‌ها'),
                  for (final f in _incoming)
                    _row(f, [
                      GameButton.green(
                        onPressed: () => _act('accept', f.publicId),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minHeight: 0,
                        fontSize: 12,
                        child: const Text('پذیرش'),
                      ),
                      const SizedBox(width: 6),
                      GameButton.ghost(
                        onPressed: () => _act('reject', f.publicId),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minHeight: 0,
                        fontSize: 12,
                        child: const Text('رد'),
                      ),
                    ]),
                  const SizedBox(height: 20),
                ],
                _sectionTitle('دوستان'),
                if (friends.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0x33000000),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                        'هنوز دوستی ندارید — با شناسه عددی اضافه کنید.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14, color: Color(0x8CFFFFFF))),
                  )
                else
                  for (final f in friends)
                    _row(f, [
                      GameButton.ghost(
                        onPressed: () => _act('remove', f.publicId),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minHeight: 0,
                        fontSize: 12,
                        child: const Text('✕'),
                      ),
                    ]),
                if (_outgoing.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _sectionTitle('ارسال‌شده'),
                  for (final f in _outgoing)
                    _row(f, [
                      GameButton.ghost(
                        onPressed: () => _act('cancel', f.publicId),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minHeight: 0,
                        fontSize: 12,
                        child: const Text('لغو'),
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
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: GameColors.gold)),
      );

  Widget _row(_FriendRow f, List<Widget> actions) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0x40000000),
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
                            avatar: f.avatar, frame: f.frame, size: 44),
                        PositionedDirectional(
                          bottom: -2,
                          end: -2,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: f.online
                                  ? const Color(0xFF5FE39B)
                                  : const Color(0x40FFFFFF),
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: const Color(0xFF0E2A1F), width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold)),
                          Text(
                            '${f.inMatch ? 'در بازی' : f.online ? 'آنلاین' : 'آفلاین'} · سطح ${faNum(f.level)}',
                            style: const TextStyle(
                                fontSize: 11, color: Color(0x8CFFFFFF)),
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

  const NotificationsScreen({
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
          for (final e in (r['items'] as List? ?? const []))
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
      if (mounted) setState(() => _items = const []);
    }
  }

  String _text(_Notif x) {
    final d = x.data;
    final username = '${d['username'] ?? ''}';
    final from = '${d['from'] ?? ''}';
    final length = faNum((d['length'] as num?)?.toInt() ?? 0);
    final res = d['won'] == true ? 'بردید' : 'باختید';
    final period = '${d['period'] ?? ''}';
    final rank = faNum((d['rank'] as num?)?.toInt() ?? 0);
    return switch (x.category) {
      'friend_request' => '$username برای شما درخواست دوستی فرستاد',
      'friend_online' => '$username آنلاین شد',
      'invite' => '$from شما را به میز $length دستی دعوت کرد',
      'result' => 'بازی تمام شد: $res',
      'leaderboard' => 'جایزه رتبه‌بندی ($period): رتبه $rank',
      'system' => 'پیام ناظران',
      'announcement' => 'اطلاعیه',
      _ => 'اعلان',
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
    final items = _items;
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: 'اعلان‌ها',
          onBack: () => Navigator.of(context).pop(),
          right: GameButton.ghost(
            onPressed: _readAll,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minHeight: 0,
            fontSize: 12,
            child: const Text('علامت‌گذاری همه'),
          ),
          child: items == null
              ? const Center(child: GameSpinner())
              : items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: Text('اعلانی وجود ندارد',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 14, color: Color(0x80FFFFFF))),
                    )
                  : Column(
                      children: [
                        for (final x in items) ...[
                          FadeIn(child: _row(x)),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _row(_Notif x) {
    return GestureDetector(
      onTap: () => _read(x),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: x.read
              ? const Color(0x33000000)
              : GameColors.gold.withAlpha(31), // gold/12
          borderRadius: BorderRadius.circular(16),
          border: x.read ? null : Border.all(color: GameColors.gold.withAlpha(102)),
        ),
        child: Row(
          children: [
            Text(_notifIcons[x.category] ?? '🔔',
                style: const TextStyle(fontSize: 24)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_text(x),
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(
                    faDateTime(parseServerDate(x.at) ??
                        DateTime.now().toUtc()),
                    style: const TextStyle(
                        fontSize: 11, color: Color(0x73FFFFFF)),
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
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 6),
                minHeight: 0,
                fontSize: 12,
                child: const Text('پیوستن'),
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

  const LeaderboardScreen({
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
            for (final e in (v as List? ?? const []))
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
        _top = const [];
        _meRow = null;
      });
    }
  }

  String _val(_BoardRow r) =>
      _cat == 'winpct' ? '${faNum(r.score)}٪' : faNum(r.score);

  @override
  Widget build(BuildContext context) {
    final top = _top;
    return GameBackground(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 512),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          BackButton(
                              onPressed: () =>
                                  Navigator.of(context).pop()),
                          const SizedBox(width: 12),
                          const Text('رتبه‌بندی',
                              style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: GameColors.textMain)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Segmented<String>(
                        value: _cat,
                        options: const [
                          ('wins', 'بیشترین برد'),
                          ('winpct', 'درصد برد'),
                          ('wealth', 'ثروتمندترین‌ها'),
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
                      const SizedBox(height: 8),
                      Segmented<String>(
                        value: _kind,
                        options: const [
                          ('daily', 'روزانه'),
                          ('weekly', 'هفتگی'),
                          ('lifetime', 'تمام دوران'),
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
                      const SizedBox(height: 8),
                      Text(
                        _cat == 'winpct'
                            ? 'حداقل ${faNum(_minMatches)} بازی آنلاین لازم است'
                            : 'سه نفر برتر جایزه می‌گیرند. دوره‌ها به وقت تهران است.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11, color: Color(0x80FFFFFF)),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: top == null
                      ? const Center(child: GameSpinner())
                      : top.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.only(top: 32),
                              child: Text('هنوز موردی نیست',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: Color(0x80FFFFFF))),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                              children: [
                                for (final r in top) ...[
                                  _boardRow(r, _val(r),
                                      showCoin: _cat == 'wealth'),
                                  const SizedBox(height: 8),
                                ],
                              ],
                            ),
                ),
                if (_meRow != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('رتبه شما',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0x99FFFFFF))),
                        const SizedBox(height: 4),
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
    const medals = ['🥇', '🥈', '🥉'];
    return GestureDetector(
      onTap: () {
        if (widget.onOpenProfile != null) {
          GameAudio.click();
          widget.onOpenProfile!(r.publicId);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: r.isMe
              ? GameColors.gold.withAlpha(51)
              : const Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
          border: r.isMe ? Border.all(color: GameColors.gold) : null,
          boxShadow: pinned
              ? const [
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
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: r.rank <= 3 && r.rank >= 1
                    ? GameColors.gold
                    : const Color(0x1AFFFFFF),
                shape: BoxShape.circle,
              ),
              child: Text(
                r.rank >= 1 && r.rank <= 3
                    ? medals[r.rank - 1]
                    : faNum(r.rank),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: r.rank <= 3
                      ? const Color(0xFF2A1D00)
                      : Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 12),
            AvatarWidget(avatar: r.avatar, frame: r.frame, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  Text('سطح ${faNum(r.level)}',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0x80FFFFFF))),
                ],
              ),
            ),
            if (r.move != null && r.move != 0) ...[
              Text(
                '${r.move! > 0 ? '▲' : '▼'}${faNum(math.max(r.move!.abs(), 0))}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: r.move! > 0
                      ? const Color(0xFF7BE0A8)
                      : const Color(0xFFFF8F86),
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (r.isNew) ...[
              const Text('NEW',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: GameColors.linkBlue)),
              const SizedBox(width: 8),
            ],
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(val,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: GameColors.gold)),
                if (showCoin) ...[
                  const SizedBox(width: 4),
                  const Coin(size: 14),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
