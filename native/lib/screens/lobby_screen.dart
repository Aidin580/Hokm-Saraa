import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/screen_scaffold.dart';
import 'online_match_screen.dart';

/// Lobby room (web Lobby.tsx): 2×2 seats, ready toggles, host start,
/// matchmaking countdown, friend invites. Polls every ~1.2s.
class LobbyScreen extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<Me>? onMeChanged;

  const LobbyScreen({super.key, required this.api, this.onMeChanged});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  Map<String, dynamic>? _lobby;
  int _skew = 0; // serverNow - clientNow at last poll
  bool _sawLobby = false;
  bool _navigated = false;
  bool _leaving = false;
  Timer? _poll;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(milliseconds: 1200), (_) => _load());
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _refreshMe() async {
    final cb = widget.onMeChanged;
    if (cb == null) return;
    try {
      final r = await widget.api.fetchMe();
      cb(r.me);
    } catch (_) {}
  }

  void _goMatch(int matchId) {
    if (_navigated) return;
    _navigated = true;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => OnlineMatchScreen(api: widget.api, matchId: matchId),
    ));
  }

  Future<void> _load() async {
    if (_leaving) return;
    try {
      final r = await widget.api.lobbyState();
      if (!mounted) return;
      final active = (r['activeMatchId'] as num?)?.toInt();
      final lobby = r['lobby'] is Map
          ? Map<String, dynamic>.from(r['lobby'] as Map)
          : null;
      if (lobby != null) {
        _sawLobby = true;
        _skew = ((lobby['serverNow'] as num?)?.toInt() ?? 0) -
            DateTime.now().millisecondsSinceEpoch;
      }
      setState(() {
        _lobby = lobby;
      });
      if (active != null) {
        await _refreshMe();
        if (mounted) _goMatch(active);
      } else if (lobby == null && _sawLobby) {
        // Room closed/started elsewhere and no active match: back out.
        if (!_navigated && !_leaving) Navigator.of(context).maybePop();
      }
    } catch (_) {
      // retry on next poll
    }
  }

  Future<void> _act(Map<String, dynamic> body) async {
    try {
      final r = await widget.api.lobbyAction(body);
      if (!mounted) return;
      final matchId = (r['matchId'] as num?)?.toInt();
      if (matchId != null) {
        await _refreshMe();
        if (mounted) _goMatch(matchId);
      } else {
        await _load();
      }
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
      await _load();
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    try {
      await widget.api.lobbyAction({'action': 'leave'});
    } catch (_) {}
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _inviteFriends() async {
    List<dynamic> friends = [];
    try {
      final r = await widget.api.friendsState();
      friends = (r['friends'] as List?) ?? [];
    } catch (e) {
      if (mounted) {
        showGameToast(
            context, e is ApiException ? errorFa(e.code) : errorFa('network'));
      }
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GameColors.panel,
        title: const Text('دعوت با آیدی',
            style: TextStyle(color: GameColors.gold, fontSize: 17)),
        content: SizedBox(
          width: 340,
          child: friends.isEmpty
              ? const Text('دوستی ندارید',
                  style: TextStyle(color: Colors.white54))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final raw in friends)
                      if (raw is Map)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0x40000000),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              AvatarWidget(
                                  avatar: '${raw['avatar'] ?? 'av_cyrus'}',
                                  frame: '${raw['frame'] ?? 'fr_basic'}',
                                  size: 40),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text('${raw['username'] ?? ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                      raw['inMatch'] == true
                                          ? 'در بازی'
                                          : raw['online'] == true
                                              ? 'آنلاین'
                                              : 'آفلاین',
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.white54),
                                    ),
                                  ],
                                ),
                              ),
                              FilledButton(
                                onPressed: raw['online'] == true &&
                                        raw['inMatch'] != true
                                    ? () async {
                                        try {
                                          await widget.api.lobbyAction({
                                            'action': 'invite',
                                            'publicId':
                                                (raw['publicId'] as num)
                                                    .toInt(),
                                          });
                                          if (ctx.mounted) {
                                            showGameToast(
                                                ctx, 'دعوت ارسال شد');
                                          }
                                        } on ApiException catch (e) {
                                          if (ctx.mounted) {
                                            showGameToast(
                                                ctx, errorFa(e.code));
                                          }
                                        } catch (_) {
                                          if (ctx.mounted) {
                                            showGameToast(ctx,
                                                errorFa('network'));
                                          }
                                        }
                                      }
                                    : null,
                                style: FilledButton.styleFrom(
                                    backgroundColor: GameColors.gold,
                                    foregroundColor: const Color(0xFF2A1D00),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 6),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap),
                                child: const Text('دعوت',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('بستن')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lb = _lobby;
    if (lb == null) {
      return const Scaffold(
        backgroundColor: GameColors.bg,
        body: Center(
            child: CircularProgressIndicator(color: GameColors.gold)),
      );
    }
    final length = (lb['length'] as num?)?.toInt() ?? 3;
    final fee = (lb['fee'] as num?)?.toInt() ?? 0;
    final mySeat = (lb['mySeat'] as num?)?.toInt() ?? 0;
    final isPublic = lb['isPublic'] == true;
    final isHost = lb['isHost'] == true;
    final searchUntil = (lb['searchUntil'] as num?)?.toInt();
    final hostPid = (lb['hostPublicId'] as num?)?.toInt();
    final members = <int, Map<String, dynamic>>{};
    for (final raw in (lb['members'] as List? ?? [])) {
      if (raw is Map) {
        final m = Map<String, dynamic>.from(raw);
        members[(m['seat'] as num?)?.toInt() ?? -1] = m;
      }
    }
    Map<String, dynamic>? mine;
    for (final m in members.values) {
      if ((m['seat'] as num?)?.toInt() == mySeat) mine = m;
    }
    final secs = searchUntil != null
        ? ((searchUntil - (DateTime.now().millisecondsSinceEpoch + _skew)) /
                1000)
            .ceil()
            .clamp(0, 9999)
        : null;
    final allReady =
        members.isNotEmpty && members.values.every((m) => m['ready'] == true);

    return GameScreenScaffold(
      title: 'لابی · ${faNum(length)} دست',
      onBack: _leave,
      right: CoinsChip(coins: fee),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'صندلی روشن یعنی پر شده. روی صندلی خالی بزنید تا بنشینید.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 4,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (_, seat) {
                final m = members[seat];
                final sameTeam = seat % 2 == mySeat % 2;
                final isMe = seat == mySeat;
                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: m == null ? () => _act({'action': 'seat', 'seat': seat}) : null,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: GameColors.panel,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: isMe
                              ? GameColors.gold
                              : m == null
                                  ? const Color(0x40FFFFFF)
                                  : GameColors.line,
                          width: isMe ? 2 : 1),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: sameTeam
                                  ? GameColors.gold
                                  : const Color(0x26FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(sameTeam ? 'تیم شما' : 'تیم حریف',
                                style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: sameTeam
                                        ? const Color(0xFF2A1D00)
                                        : Colors.white70)),
                          ),
                        ),
                        const Spacer(),
                        if (m != null) ...[
                          AvatarWidget(
                              avatar: '${m['avatar'] ?? 'av_cyrus'}',
                              frame: '${m['frame'] ?? 'fr_basic'}',
                              size: 54),
                          const SizedBox(height: 6),
                          Text(
                            '${(m['publicId'] as num?)?.toInt() == hostPid ? '👑 ' : ''}${m['username'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            m['ready'] == true ? '✓ آماده' : 'آماده نیست',
                            style: TextStyle(
                                fontSize: 12,
                                color: m['ready'] == true
                                    ? const Color(0xFF7BE0A8)
                                    : Colors.white54),
                          ),
                        ] else ...[
                          Container(
                            width: 54,
                            height: 54,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: const Color(0x4DFFFFFF),
                                  width: 2),
                            ),
                            child: const Text('+',
                                style: TextStyle(
                                    fontSize: 24, color: Colors.white38)),
                          ),
                          const SizedBox(height: 6),
                          const Text('خالی',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.white38)),
                        ],
                        const Spacer(),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (secs != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0x4D000000),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: GameColors.gold)),
                    const SizedBox(width: 10),
                    Text('در حال جستجو… ${faNum(secs)} ثانیه',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (!isPublic && mine != null)
              FilledButton(
                onPressed: () => _act({
                  'action': 'ready',
                  'ready': mine!['ready'] != true,
                }),
                style: FilledButton.styleFrom(
                    backgroundColor: mine['ready'] == true
                        ? const Color(0xFF5B1D1D)
                        : const Color(0xFF2F9A68),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                child: Text(mine['ready'] == true ? 'آماده نیستم' : 'آماده‌ام'),
              ),
            if (isHost && searchUntil == null) ...[
              FilledButton(
                onPressed: allReady ? () => _act({'action': 'start'}) : null,
                style: FilledButton.styleFrom(
                    backgroundColor: GameColors.gold,
                    foregroundColor: const Color(0xFF2A1D00),
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                child: Text(members.length == 4
                    ? 'شروع بازی'
                    : 'شروع بازی (پر کردن با هوش مصنوعی)'),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              onPressed: _inviteFriends,
              icon: const Text('✉️'),
              label: const Text('دعوت با آیدی'),
              style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12)),
            ),
          ],
        ),
      ),
    );
  }
}
