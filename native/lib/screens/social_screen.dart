import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/screen_scaffold.dart';

class _Person {
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final int level;
  final bool online;
  final bool inMatch;

  const _Person({
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    required this.level,
    required this.online,
    required this.inMatch,
  });

  factory _Person.fromJson(Map<String, dynamic> j) => _Person(
        publicId: (j['publicId'] as num?)?.toInt() ?? 0,
        username: '${j['username'] ?? ''}',
        avatar: '${j['avatar'] ?? 'av_cyrus'}',
        frame: '${j['frame'] ?? 'fr_basic'}',
        level: (j['level'] as num?)?.toInt() ?? 1,
        online: j['online'] == true,
        inMatch: j['inMatch'] == true,
      );
}

List<_Person> _people(dynamic v) => v is List
    ? [
        for (final e in v)
          if (e is Map) _Person.fromJson(Map<String, dynamic>.from(e)),
      ]
    : [];

/// Friends (web Friends): add by public ID, requests in/out, remove.
class FriendsScreen extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<int> onOpenProfile;

  const FriendsScreen(
      {super.key, required this.api, required this.onOpenProfile});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  List<_Person>? _friends;
  List<_Person> _incoming = [];
  List<_Person> _outgoing = [];
  final _pidCtrl = TextEditingController();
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
      setState(() {
        _friends = _people(r['friends']);
        _incoming = _people(r['incoming']);
        _outgoing = _people(r['outgoing']);
      });
    } catch (_) {
      if (mounted) setState(() => _friends ??= []);
    }
  }

  Future<void> _act(String action, int publicId) async {
    try {
      await widget.api.friendAction(action, publicId);
      GameAudio.click();
      await _load();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    }
  }

  Future<void> _sendRequest() async {
    final digits = _pidCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return;
    try {
      await widget.api.friendAction('request', int.parse(digits));
      GameAudio.click();
      if (!mounted) return;
      showGameToast(context, 'درخواست ارسال شد');
      _pidCtrl.clear();
      await _load();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    }
  }

  Widget _row(_Person f, {List<Widget> actions = const []}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x40000000),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => widget.onOpenProfile(f.publicId),
            child: Stack(
              children: [
                AvatarWidget(avatar: f.avatar, frame: f.frame, size: 44),
                PositionedDirectional(
                  bottom: 0,
                  end: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color:
                          f.online ? const Color(0xFF5FE39B) : Colors.white38,
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF0E2A1F), width: 2),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: () => widget.onOpenProfile(f.publicId),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  Text(
                    '${f.inMatch ? 'در بازی' : f.online ? 'آنلاین' : 'آفلاین'} · سطح ${faNum(f.level)}',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                ],
              ),
            ),
          ),
          for (final a in actions) ...[a, const SizedBox(width: 6)],
        ],
      ),
    );
  }

  Widget _smallBtn(String label, VoidCallback? onPressed, {bool danger = false}) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: danger ? const Color(0xFF5B1D1D) : GameColors.gold,
        foregroundColor: danger ? Colors.white : const Color(0xFF2A1D00),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12),
      ),
      child: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final friends = _friends;
    return GameScreenScaffold(
      title: 'دوستان',
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: panelDecoration(),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                      enableSuggestions: false,
                      autocorrect: false,
                    controller: _pidCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      hintText: 'آیدی دوست (عدد)',
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _sendRequest,
                  style: FilledButton.styleFrom(
                      backgroundColor: GameColors.gold,
                      foregroundColor: const Color(0xFF2A1D00)),
                  child: const Text('ارسال درخواست'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (friends == null)
            const Center(
                child: CircularProgressIndicator(color: GameColors.gold))
          else ...[
            if (_incoming.isNotEmpty) ...[
              const Text('درخواست‌ها',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: GameColors.gold)),
              const SizedBox(height: 8),
              for (final f in _incoming)
                _row(f, actions: [
                  _smallBtn('پذیرش', () => _act('accept', f.publicId)),
                  _smallBtn('رد', () => _act('reject', f.publicId),
                      danger: true),
                ]),
              const SizedBox(height: 8),
            ],
            const Text('دوستان',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: GameColors.gold)),
            const SizedBox(height: 8),
            if (friends.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0x33000000),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Text('هنوز دوستی ندارید',
                    style: TextStyle(color: Colors.white54)),
              )
            else
              for (final f in friends)
                _row(f, actions: [
                  _smallBtn('✕', () => _act('remove', f.publicId),
                      danger: true),
                ]),
            if (_outgoing.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('ارسال‌شده‌ها',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white70)),
              const SizedBox(height: 8),
              for (final f in _outgoing)
                _row(f, actions: [
                  _smallBtn('لغو', () => _act('cancel', f.publicId),
                      danger: true),
                ]),
            ],
          ],
        ],
      ),
    );
  }
}

/// Leaderboard (web Leaderboard): category × period segmented boards.
class LeaderboardScreen extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<int> onOpenProfile;

  const LeaderboardScreen(
      {super.key, required this.api, required this.onOpenProfile});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  String _cat = 'wins';
  String _kind = 'daily';
  List<Map<String, dynamic>>? _top;
  Map<String, dynamic>? _meRow;
  int _minMatches = 0;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final gen = ++_gen;
    try {
      final r = await widget.api.leaderboard(_cat, _kind);
      if (!mounted || gen != _gen) return;
      setState(() {
        _top = [
          for (final e in (r['top'] as List? ?? []))
            if (e is Map) Map<String, dynamic>.from(e),
        ];
        _meRow = r['me'] is Map
            ? Map<String, dynamic>.from(r['me'] as Map)
            : null;
        _minMatches = (r['minMatches'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _top = [];
        _meRow = null;
      });
    }
  }

  String _value(Map<String, dynamic> r) {
    final score = (r['score'] as num?)?.toDouble() ?? 0;
    if (_cat == 'winpct') return '${faNum(score.round())}٪';
    return _cat == 'wealth' ? '${faNum(score.round())} 🪙' : faNum(score.round());
  }

  Widget _row(Map<String, dynamic> r, {bool pinned = false}) {
    final rank = (r['rank'] as num?)?.toInt() ?? 0;
    final isMe = r['isMe'] == true;
    final move = (r['move'] as num?)?.toInt();
    final pid = (r['publicId'] as num?)?.toInt() ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => widget.onOpenProfile(pid),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isMe ? const Color(0x33ECBF62) : const Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: isMe ? GameColors.gold : Colors.transparent),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: rank <= 3 ? GameColors.gold : const Color(0x26FFFFFF),
                shape: BoxShape.circle,
              ),
              child: Text(
                rank <= 3 ? ['🥇', '🥈', '🥉'][rank - 1] : faNum(rank),
                style: TextStyle(
                    fontSize: rank <= 3 ? 15 : 12,
                    fontWeight: FontWeight.bold,
                    color:
                        rank <= 3 ? const Color(0xFF2A1D00) : Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            AvatarWidget(
                avatar: '${r['avatar'] ?? 'av_cyrus'}',
                frame: '${r['frame'] ?? 'fr_basic'}',
                size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r['username'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  Text('سطح ${faNum((r['level'] as num?)?.toInt() ?? 1)}',
                      style: const TextStyle(
                          fontSize: 11, color: Colors.white54)),
                ],
              ),
            ),
            if (move != null && move != 0)
              Text(
                '${move > 0 ? '▲' : '▼'}${faNum(move.abs())}',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: move > 0
                        ? const Color(0xFF7BE0A8)
                        : const Color(0xFFFF8F86)),
              ),
            if (r['isNew'] == true) ...[
              const SizedBox(width: 6),
              const Text('NEW',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF7CC4FF))),
            ],
            const SizedBox(width: 8),
            Text(_value(r),
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: GameColors.gold)),
          ],
        ),
      ),
    );
  }

  Widget _seg(List<(String, String)> opts, String value, ValueChanged<String> onChanged) {
    return Row(
      children: [
        for (var i = 0; i < opts.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: i < opts.length - 1 ? 8 : 0),
              child: ChoiceChip(
                label: Text(opts[i].$2),
                selected: value == opts[i].$1,
                onSelected: (_) {
                  GameAudio.click();
                  onChanged(opts[i].$1);
                },
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return GameScreenScaffold(
      title: 'رتبه‌بندی',
      child: Column(
        children: [
          _seg([
            ('wins', 'بیشترین برد'),
            ('winpct', 'درصد برد'),
            ('wealth', 'ثروتمندترین'),
          ], _cat, (v) {
            setState(() {
              _cat = v;
              _top = null;
            });
            _load();
          }),
          const SizedBox(height: 8),
          _seg([
            ('daily', 'روزانه'),
            ('weekly', 'هفتگی'),
            ('lifetime', 'همیشه'),
          ], _kind, (v) {
            setState(() {
              _kind = v;
              _top = null;
            });
            _load();
          }),
          const SizedBox(height: 6),
          Text(
            _cat == 'winpct'
                ? 'حداقل ${faNum(_minMatches == 0 ? 10 : _minMatches)} بازی برای ورود به جدول درصد برد'
                : 'جایزه‌ی رتبه‌های برتر روزانه و هفتگی خودکار پرداخت می‌شود.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _top == null
                ? const Center(
                    child: CircularProgressIndicator(color: GameColors.gold))
                : _top!.isEmpty
                    ? const Center(
                        child: Text('هنوز رکوردی ثبت نشده است',
                            style: TextStyle(color: Colors.white54)))
                    : ListView.builder(
                        itemCount: _top!.length,
                        itemBuilder: (_, i) => _row(_top![i]),
                      ),
          ),
          if (_meRow != null) ...[
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('رتبه‌ی شما',
                  style: TextStyle(fontSize: 11, color: Colors.white60)),
            ),
            const SizedBox(height: 4),
            _row(_meRow!, pinned: true),
          ],
        ],
      ),
    );
  }
}

class _Notif {
  final int id;
  final String category;
  final Map<String, dynamic> data;
  final bool read;
  const _Notif(this.id, this.category, this.data, this.read);
}

/// Notifications (web Notifications): list, mark read, join invites.
class NotificationsScreen extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<int> onJoinLobby;

  const NotificationsScreen(
      {super.key, required this.api, required this.onJoinLobby});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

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
                (e['id'] as num?)?.toInt() ?? 0,
                '${e['category'] ?? ''}',
                e['data'] is Map
                    ? Map<String, dynamic>.from(e['data'] as Map)
                    : const {},
                e['read'] == true,
              ),
        ];
      });
    } catch (_) {
      if (mounted) setState(() => _items ??= []);
    }
  }

  String _text(_Notif x) {
    final d = x.data;
    switch (x.category) {
      case 'friend_request':
        return '${d['username'] ?? ''} درخواست دوستی فرستاد';
      case 'friend_online':
        return '${d['username'] ?? ''} آنلاین شد';
      case 'invite':
        return '${d['from'] ?? ''} تو را به یک بازی دعوت کرد';
      case 'result':
        return d['won'] == true ? 'بازی را بردید 🏆' : 'بازی را باختید';
      case 'leaderboard':
        return 'رتبه ${faNum((d['rank'] as num?)?.toInt() ?? 0)} در ${d['period'] ?? ''}';
      case 'announcement':
        return 'اعلان جدید';
      case 'system':
        return 'پیام سیستم';
      default:
        return 'اعلان جدید';
    }
  }

  String _emoji(String cat) => switch (cat) {
        'friend_request' => '👋',
        'friend_online' => '🟢',
        'invite' => '🎴',
        'result' => '🏁',
        'leaderboard' => '🏆',
        'system' => '⚠️',
        'announcement' => '📣',
        _ => '🔔',
      };

  Future<void> _tapInvite(_Notif x) async {
    final lobbyId = (x.data['lobbyId'] as num?)?.toInt();
    GameAudio.click();
    try {
      await widget.api.markNotification(x.id);
    } catch (_) {}
    if (!mounted) return;
    await _load();
    if (lobbyId != null) widget.onJoinLobby(lobbyId);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return GameScreenScaffold(
      title: 'اعلان‌ها',
      right: items != null && items.isNotEmpty
          ? TextButton(
              onPressed: () async {
                try {
                  await widget.api.markAllNotifications();
                  await _load();
                } catch (_) {}
              },
              child: const Text('خواندن همه',
                  style: TextStyle(fontSize: 12, color: GameColors.gold)),
            )
          : null,
      child: items == null
          ? const Center(
              child: CircularProgressIndicator(color: GameColors.gold))
          : items.isEmpty
              ? const Center(
                  child: Text('اعلان تازه‌ای ندارید',
                      style: TextStyle(color: Colors.white54)))
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final x = items[i];
                    final isInvite = x.category == 'invite' && !x.read;
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () async {
                        GameAudio.click();
                        try {
                          await widget.api.markNotification(x.id);
                          await _load();
                        } catch (_) {}
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: x.read
                              ? const Color(0x33000000)
                              : const Color(0x1FECBF62),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: x.read
                                  ? Colors.transparent
                                  : GameColors.line),
                        ),
                        child: Row(
                          children: [
                            Text(_emoji(x.category),
                                style: const TextStyle(fontSize: 22)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(_text(x),
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold)),
                            ),
                            if (isInvite)
                              FilledButton(
                                onPressed: () => _tapInvite(x),
                                style: FilledButton.styleFrom(
                                    backgroundColor: GameColors.gold,
                                    foregroundColor: const Color(0xFF2A1D00),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 6),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap),
                                child: const Text('پیوستن',
                                    style: TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
