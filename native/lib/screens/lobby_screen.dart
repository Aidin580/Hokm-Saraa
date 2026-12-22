import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';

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

  const LobbyScreen({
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
  List<_Member> _members = const [];
  int _length = 3;
  bool _isPublic = true;
  bool _isHost = false;
  int _fee = 100;
  int? _hostPublicId;
  int? _searchUntil;
  int _mySeat = -1;
  int _skew = 0;
  bool _navigated = false;
  Timer? _poll;
  Timer? _tick;
  int _nowMs = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(milliseconds: 1200), (_) => _load());
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) {
        setState(() => _nowMs = DateTime.now().millisecondsSinceEpoch);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_navigated) return;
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
        if (mounted) Navigator.of(context).pop();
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
        if (serverNow != null) {
          _skew = serverNow - DateTime.now().millisecondsSinceEpoch;
        }
        _members = [
          for (final e in (m['members'] as List? ?? const []))
            if (e is Map) _Member.fromJson(Map<String, dynamic>.from(e)),
        ];
      });
    } catch (_) {
      // retry next poll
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
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _invite() async {
    List<_Friend> friends = const [];
    try {
      final r = await widget.api.friendsState();
      friends = [
        for (final e in (r['friends'] as List? ?? const []))
          if (e is Map) _Friend.fromJson(Map<String, dynamic>.from(e)),
      ];
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
      return;
    } catch (_) {
      toastErr(errorFa('network'));
      return;
    }
    if (!mounted) return;
    await showGameModal<void>(
      context,
      title: 'دعوت دوست',
      child: friends.isEmpty
          ? const Text('هنوز دوستی ندارید — با شناسه عددی اضافه کنید.',
              style: TextStyle(fontSize: 14, color: Color(0x99FFFFFF)))
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in friends) ...[
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0x40000000),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        AvatarWidget(
                            avatar: f.avatar, frame: f.frame, size: 40),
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
                                f.inMatch
                                    ? 'در بازی'
                                    : f.online
                                        ? 'آنلاین'
                                        : 'آفلاین',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: f.online
                                        ? const Color(0xFF7BE0A8)
                                        : const Color(0x66FFFFFF)),
                              ),
                            ],
                          ),
                        ),
                        GameButton.gold(
                          onPressed: (!f.online || f.inMatch)
                              ? null
                              : () async {
                                  try {
                                    await widget.api.lobbyAction({
                                      'action': 'invite',
                                      'publicId': f.publicId,
                                    });
                                    toastOk('دعوت ارسال شد');
                                  } on ApiException catch (e) {
                                    toastErr(errorFa(e.code));
                                  }
                                },
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          minHeight: 0,
                          fontSize: 12,
                          child: const Text('دعوت'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_lobby == null) {
      return const GameBackground(
        child: Center(child: GameSpinner()),
      );
    }
    final mine = _members.where((m) => m.seat == _mySeat).toList();
    final myMember = mine.isEmpty ? null : mine.first;
    final allReady = _members.isNotEmpty &&
        _members.every((m) => m.ready);
    final secs = _searchUntil == null
        ? null
        : ((_searchUntil! - (_nowMs + _skew)) / 1000).ceil().clamp(0, 9999);

    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: 'لابی · ${faNum(_length)} دست',
          onBack: _back,
          right: CoinsChip(coins: _fee),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('صندلی را انتخاب کنید — صندلی‌های روبه‌رو هم‌تیمی‌اند.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF))),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.05,
                children: [
                  for (var seat = 0; seat < 4; seat++) _seatCard(seat),
                ],
              ),
              if (secs != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0x4D000000),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const GameSpinner(size: 20),
                      const SizedBox(width: 12),
                      Text('در جستجوی بازیکن… ${faNum(secs)}s',
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: GameColors.gold)),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (!_isPublic && myMember != null)
                GameButton.green(
                  expand: true,
                  onPressed: () =>
                      _act({'action': 'ready', 'ready': !myMember.ready}),
                  child: Text(myMember.ready ? 'آماده نیست' : 'آماده'),
                ),
              if (_isHost && _searchUntil == null) ...[
                if (!_isPublic && myMember != null)
                  const SizedBox(height: 12),
                GameButton.gold(
                  expand: true,
                  onPressed: allReady ? () => _act({'action': 'start'}) : null,
                  child: Text(_members.length == 4
                      ? 'شروع بازی'
                      : 'شروع بازی (صندلی‌های خالی توسط مچ‌میکینگ پر می‌شود)'),
                ),
              ],
              const SizedBox(height: 12),
              GameButton.ghost(
                expand: true,
                onPressed: _invite,
                child: const Text('✉️ دعوت دوست'),
              ),
            ],
          ),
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: myTeam ? GameColors.gold : const Color(0x26FFFFFF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(myTeam ? 'تیم شما' : 'حریف',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: myTeam ? const Color(0xFF2A1D00) : Colors.white)),
      ),
    );

    Widget inner;
    if (m != null) {
      inner = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AvatarWidget(avatar: m.avatar, frame: m.frame, size: 56),
          const SizedBox(height: 8),
          Text('${m.publicId == _hostPublicId ? '👑 ' : ''}${m.username}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(m.ready ? '✓ آماده' : 'آماده نیست',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: m.ready
                      ? const Color(0xFF7BE0A8)
                      : const Color(0x80FFFFFF))),
        ],
      );
      return GestureDetector(
        onTap: () {
          if (m.publicId > 0) widget.onOpenProfile?.call(m.publicId);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 132),
          padding: const EdgeInsets.all(12),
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
                color: const Color(0x4DFFFFFF), width: 2),
          ),
          child: const Text('+',
              style: TextStyle(fontSize: 24, color: Color(0x66FFFFFF))),
        ),
        const SizedBox(height: 8),
        const Text('صندلی خالی',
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
            constraints: const BoxConstraints(minHeight: 132),
            padding: const EdgeInsets.all(12),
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
