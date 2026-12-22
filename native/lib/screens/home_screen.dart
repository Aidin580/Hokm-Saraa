import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/dialogs.dart';
import '../widgets/game_background.dart';
import '../core/game_audio.dart';
import '../game/hokm_ai.dart';
import '../widgets/rewarded_ad.dart';
import 'boot_screen.dart';
import 'lobby_screen.dart';
import 'match_screen.dart';
import 'online_match_screen.dart';
import 'online_setup_screen.dart';
import 'placeholder_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'social_screen.dart';
import 'store_screen.dart';

/// Home screen, mirroring web Home (src/components/screens/Home.tsx):
/// profile/coins header, floating logo, online/offline play buttons,
/// announcement strip, and the store/friends/leaderboard bottom nav.
class HomeScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final int unread;
  final AppConfig? cfg;
  final bool online;

  const HomeScreen({
    super.key,
    required this.api,
    required this.me,
    this.unread = 0,
    this.cfg,
    this.online = true,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin {
  late Me _me;
  late int _unread;
  int? _onlineCount;
  bool _dailyAvail = false;
  Timer? _onlineTimer;

  late final AnimationController _floatCtrl;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _me = widget.me;
    _unread = widget.unread;

    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    GameAudio.syncMusic();
    if (widget.online) {
      _loadOnlineCount();
      _loadDaily();
      _flushPendingOffline();
      _onlineTimer =
          Timer.periodic(const Duration(seconds: 15), (_) => _loadOnlineCount());
    }
  }

  @override
  void dispose() {
    _onlineTimer?.cancel();
    _floatCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOnlineCount() async {
    try {
      final count = await widget.api.onlineCount();
      if (!mounted) return;
      setState(() => _onlineCount = count);
    } catch (_) {
      // Keep last known value.
    }
  }

  Future<void> _loadDaily() async {
    try {
      final status = await widget.api.dailyStatus();
      if (!mounted) return;
      setState(() => _dailyAvail = status.available);
    } catch (_) {
      // Gift button still opens the dialog; it handles errors itself.
    }
  }

  Future<void> _refreshMe() async {
    try {
      final result = await widget.api.fetchMe();
      if (!mounted) return;
      setState(() {
        _me = result.me;
        _unread = result.unread;
      });
    } catch (_) {
      // Offline: keep cached profile.
    }
  }

  void _open(PlaceholderScreen screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _nav(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen));
    if (mounted && widget.online) await _refreshMe();
  }

  void _openProfile(int publicId) {
    _nav(ProfileScreen(
      api: widget.api,
      publicId: publicId,
      onMeChanged: (m) {
        if (mounted) setState(() => _me = m);
      },
    ));
  }

  Future<void> _joinLobbyById(int lobbyId) async {
    try {
      final r = await widget.api
          .lobbyAction({'action': 'join', 'lobbyId': lobbyId});
      await _refreshMe();
      if (!mounted) return;
      final matchId = (r['matchId'] as num?)?.toInt();
      if (matchId != null) {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) =>
                OnlineMatchScreen(api: widget.api, matchId: matchId)));
      } else {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LobbyScreen(
                api: widget.api,
                onMeChanged: (m) {
                  if (mounted) setState(() => _me = m);
                })));
      }
      if (mounted && widget.online) await _refreshMe();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'in_lobby') {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LobbyScreen(
                api: widget.api,
                onMeChanged: (m) {
                  if (mounted) setState(() => _me = m);
                })));
      } else {
        _toast(errorFa(e.code));
      }
    } catch (_) {
      if (mounted) _toast(errorFa('network'));
    }
  }

  Future<void> _watchAd() async {
    if (!widget.online) {
      _toast('برای تماشای تبلیغ به اینترنت نیاز دارید');
      return;
    }
    final ok = await showRewardedAd(context, widget.api,
        placement: 'home', cfg: widget.cfg);
    if (!mounted) return;
    if (ok) {
      GameAudio.coin();
      _toast('جایزه دریافت شد');
      await _refreshMe();
    }
  }

  String _newOfflineId() =>
      '${DateTime.now().microsecondsSinceEpoch}offline'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');

  Future<void> _queuePendingOffline(String id) async {
    final prefs = widget.api.prefs;
    final list = prefs.getStringList('hs_pending_offline') ?? [];
    await prefs.setStringList('hs_pending_offline', [...list, id]);
  }

  Future<void> _flushPendingOffline() async {
    final prefs = widget.api.prefs;
    var ids = prefs.getStringList('hs_pending_offline') ?? [];
    if (ids.isEmpty) return;
    final remaining = <String>[];
    var settledAny = false;
    for (final id in ids) {
      try {
        await widget.api.startOfflineFee(id, queued: true);
        settledAny = true;
      } catch (_) {
        remaining.add(id);
      }
    }
    ids = remaining;
    await prefs.setStringList('hs_pending_offline', ids);
    if (settledAny && mounted) await _refreshMe();
  }

  Future<void> _openOffline() async {
    final fee = widget.cfg?.offlineFee ?? 75;
    var length = 5;
    var level = AiLevel.medium;
    final res = await showDialog<(int, AiLevel)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: GameColors.panel,
          title: const Text('بازی آفلاین',
              style: TextStyle(color: GameColors.gold, fontSize: 18)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('ورودی بازی آفلاین: ${faNum(fee)} سکه',
                  style: const TextStyle(fontSize: 12, color: Colors.white60)),
              const SizedBox(height: 12),
              const Text('طول بازی',
                  style: TextStyle(fontSize: 14, color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final l in [3, 5, 7])
                    ChoiceChip(
                      label: Text('${faNum(l)} دست'),
                      selected: length == l,
                      onSelected: (_) => setLocal(() => length = l),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Text('سطح هوش مصنوعی',
                  style: TextStyle(fontSize: 14, color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final e in [
                    (AiLevel.easy, 'آسان'),
                    (AiLevel.medium, 'متوسط'),
                    (AiLevel.hard, 'سخت'),
                  ])
                    ChoiceChip(
                      label: Text(e.$2),
                      selected: level == e.$1,
                      onSelected: (_) => setLocal(() => level = e.$1),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop((length, level)),
              style: FilledButton.styleFrom(
                backgroundColor: GameColors.gold,
                foregroundColor: const Color(0xFF2A1D00),
              ),
              child: const Text('شروع بازی'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;
    // Offline entry fee (web OfflineSetup): charge up front when
    // online; when unreachable, queue it to settle on next sync.
    final offlineId = _newOfflineId();
    if (widget.online) {
      try {
        final r = await widget.api.startOfflineFee(offlineId);
        GameAudio.coin();
        final balance = (r['balance'] as num?)?.toInt();
        if (!mounted) return;
        if (balance != null) setState(() => _me = _me.copyWith(coins: balance));
      } on ApiException catch (e) {
        if (!mounted) return;
        if (e.isNetwork) {
          if (_me.coins < fee) {
            _toast(errorFa('insufficient_coins'));
            return;
          }
          await _queuePendingOffline(offlineId);
          if (!mounted) return;
          setState(
              () => _me = _me.copyWith(coins: (_me.coins - fee).clamp(0, 1 << 62)));
        } else {
          _toast(errorFa(e.code));
          return;
        }
      }
    } else {
      if (_me.coins < fee) {
        _toast(errorFa('insufficient_coins'));
        return;
      }
      await _queuePendingOffline(offlineId);
      if (!mounted) return;
      setState(
          () => _me = _me.copyWith(coins: (_me.coins - fee).clamp(0, 1 << 62)));
    }
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OfflineMatchScreen(
        me: _me,
        handsLength: res.$1,
        level: res.$2,
      ),
    ));
  }

  Future<void> _openDaily() async {
    final claimed = await showDailyDialog(
      context,
      widget.api,
      fallbackRewards: null,
    );
    if (!mounted) return;
    _loadDaily();
    if (claimed == true) await _refreshMe();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _coinChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GameColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🪙', style: TextStyle(fontSize: 16)),
          const SizedBox(width: 4),
          Text(
            faNum(_me.coins),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: GameColors.gold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundIconButton({
    required String emoji,
    required String tooltip,
    required VoidCallback? onPressed,
    int? badge,
    bool ping = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0x40000000),
            shape: BoxShape.circle,
            border: Border.all(color: GameColors.line),
          ),
          alignment: Alignment.center,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 19)),
              if (ping)
                PositionedDirectional(
                  top: -2,
                  end: -2,
                  child: FadeTransition(
                    opacity: Tween<double>(begin: 0.35, end: 1).animate(_pulseCtrl),
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: GameColors.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              if (badge != null && badge > 0)
                PositionedDirectional(
                  top: -6,
                  end: -8,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: GameColors.danger,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      faNum(badge),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playButton({
    required String title,
    required String sub,
    required List<Color> gradient,
    required Color fg,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: 258,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: enabled ? onPressed : null,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: goldButtonDecoration(gradient: gradient),
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 18, height: 2, color: fg.withOpacity(0.6)),
                      const SizedBox(width: 8),
                      Text('◆', style: TextStyle(fontSize: 9, color: fg)),
                      const SizedBox(width: 8),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('◆', style: TextStyle(fontSize: 9, color: fg)),
                      const SizedBox(width: 8),
                      Container(width: 18, height: 2, color: fg.withOpacity(0.6)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 11,
                      color: fg.withOpacity(0.75),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabButton(String emoji, String label, VoidCallback? onPressed) {
    return Expanded(
      child: Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: panelDecoration(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 20)),
                  const SizedBox(height: 3),
                  Text(label,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final announcement =
        widget.cfg != null && widget.cfg!.announcements.isNotEmpty
            ? widget.cfg!.announcements.first
            : null;
    final xpPct = _me.levelProgress.need > 0
        ? (_me.levelProgress.into / _me.levelProgress.need).clamp(0.0, 1.0)
        : 0.0;

    return GameBackground(
      child: SafeArea(
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      // Header row 1: avatar + identity/coins/level
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => _openProfile(_me.publicId),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: AvatarWidget(
                                avatar: _me.avatar,
                                frame: _me.frame.isEmpty ? null : _me.frame,
                                size: 76,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: InkWell(
                                        onTap: () =>
                                            _openProfile(_me.publicId),
                                        child: Text(
                                          _me.username,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _coinChip(),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                if (widget.online && _onlineCount != null)
                                  Row(
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(
                                          color: GameColors.onlineGreen,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '${faNum(_onlineCount!)} بازیکن آنلاین',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.white54),
                                      ),
                                    ],
                                  ),
                                if (!widget.online)
                                  const Row(
                                    children: [
                                      Icon(Icons.wifi_off,
                                          size: 13, color: Colors.white38),
                                      SizedBox(width: 4),
                                      Text(
                                        'حالت آفلاین',
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.white38),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0x66000000),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border:
                                            Border.all(color: GameColors.line),
                                      ),
                                      child: Text(
                                        'سطح ${faNum(_me.level)}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: GameColors.gold),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        child: Container(
                                          height: 8,
                                          color: const Color(0x33FFFFFF),
                                          child: Align(
                                            alignment:
                                                AlignmentDirectional.centerStart,
                                            child: FractionallySizedBox(
                                              widthFactor: xpPct,
                                              child: Container(
                                                decoration:
                                                    const BoxDecoration(
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      Color(0xFFE8C767),
                                                      Color(0xFFF3D77C),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Header row 2: gift/ad under avatar; bell/settings at far side
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 100,
                            child: Column(
                              children: [
                                _roundIconButton(
                                  emoji: '🎁',
                                  tooltip: 'جایزه روزانه',
                                  ping: _dailyAvail,
                                  onPressed: widget.online ? _openDaily : null,
                                ),
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  onPressed: _watchAd,
                                  icon: const Icon(Icons.play_arrow, size: 16),
                                  label: const Text('تماشای تبلیغ',
                                      style: TextStyle(fontSize: 11)),
                                  style: TextButton.styleFrom(
                                    foregroundColor: GameColors.gold,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          _roundIconButton(
                            emoji: '🔔',
                            tooltip: 'اعلان‌ها',
                            badge: _unread,
                            onPressed: () => _nav(NotificationsScreen(
                              api: widget.api,
                              onJoinLobby: _joinLobbyById,
                            )),
                          ),
                          const SizedBox(width: 10),
                          _roundIconButton(
                            emoji: '⚙️',
                            tooltip: 'تنظیمات',
                            onPressed: () => _nav(SettingsScreen(
                              api: widget.api,
                              me: _me,
                              onMeChanged: (m) {
                                if (mounted) setState(() => _me = m);
                              },
                              onLoggedOut: () {
                                Navigator.of(context).pushAndRemoveUntil(
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          BootScreen(api: widget.api)),
                                  (route) => false,
                                );
                              },
                            )),
                          ),
                        ],
                      ),

                      // Floating logo
                      AnimatedBuilder(
                        animation: _floatCtrl,
                        builder: (_, child) => Transform.translate(
                          offset: Offset(0, -6 * _floatCtrl.value),
                          child: child,
                        ),
                        child: Image.asset(
                          'assets/art/logo.webp',
                          width: 270,
                          errorBuilder: (_, __, ___) =>
                              const SizedBox.shrink(),
                        ),
                      ),

                      if (_me.activeMatchId != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: panelDecoration(highlighted: true),
                          child: Row(
                            mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.circle,
                                      size: 10,
                                      color: Color(0xFF5FE39B)),
                                  SizedBox(width: 8),
                                  Text(
                                    'یک بازی در جریان دارید',
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                              FilledButton(
                                onPressed: () => _nav(OnlineMatchScreen(
                                  api: widget.api,
                                  matchId: _me.activeMatchId!,
                                )),
                                style: FilledButton.styleFrom(
                                  backgroundColor: GameColors.gold,
                                  foregroundColor: const Color(0xFF2A1D00),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text('بازگشت به بازی'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      _playButton(
                        title: 'بازی آنلاین',
                        sub: 'با بازیکنان واقعی',
                        gradient: const [Color(0xFFF3D77C), Color(0xFFCFA53E)],
                        fg: const Color(0xFF2A1D00),
                        enabled: widget.online,
                        onPressed: () => _nav(OnlineSetupScreen(
                          api: widget.api,
                          me: _me,
                          cfg: widget.cfg,
                          onMeChanged: (m) {
                            if (mounted) setState(() => _me = m);
                          },
                        )),
                      ),
                      const SizedBox(height: 14),
                      _playButton(
                        title: 'بازی آفلاین',
                        sub: 'مقابل هوش مصنوعی',
                        gradient: const [Color(0xFF4ADE80), Color(0xFF16A34A)],
                        fg: const Color(0xFF052E16),
                        enabled: true,
                        onPressed: _openOffline,
                      ),

                      if (announcement != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0x4D000000),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: announcement.titleFa,
                                  style: const TextStyle(
                                      color: GameColors.gold,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12),
                                ),
                                TextSpan(
                                  text: ' — ${announcement.bodyFa}',
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      const Spacer(),

                      // Bottom nav
                      Row(
                        children: [
                          _tabButton(
                            '🛍️',
                            'فروشگاه',
                            widget.online
                                ? () => _nav(StoreScreen(
                                      api: widget.api,
                                      me: _me,
                                      onMeChanged: (m) {
                                        if (mounted) {
                                          setState(() => _me = m);
                                        }
                                      },
                                    ))
                                : null,
                          ),
                          const SizedBox(width: 8),
                          _tabButton(
                            '👥',
                            'دوستان',
                            widget.online
                                ? () => _nav(FriendsScreen(
                                      api: widget.api,
                                      onOpenProfile: _openProfile,
                                    ))
                                : null,
                          ),
                          const SizedBox(width: 8),
                          _tabButton(
                            '🏆',
                            'رتبه‌بندی',
                            widget.online
                                ? () => _nav(LeaderboardScreen(
                                      api: widget.api,
                                      onOpenProfile: _openProfile,
                                    ))
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Rules FAB (end side, above bottom nav)
            PositionedDirectional(
              bottom: 112,
              end: 16,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => showRulesDialog(context),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      shape: BoxShape.circle,
                      border: Border.all(color: GameColors.gold, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      '?',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: GameColors.gold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
