import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../game/hokm_ai.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/dialogs.dart';
import '../widgets/game_background.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';
import 'lobby_screen.dart';
import 'match_screen.dart';
import 'offline_setup_screen.dart';
import 'online_match_screen.dart';
import 'online_setup_screen.dart';
import 'onboarding_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'social_screen.dart';
import 'store_screen.dart';

bool _dailyShownThisSession = false;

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
    with SingleTickerProviderStateMixin {
  late Me _me;
  late int _unread;
  int? _onlineCount;
  bool _dailyAvail = false;
  Timer? _onlineTimer;
  DateTime? _lastBackPress;

  late final AnimationController _floatCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _me = widget.me;
    _unread = widget.unread;
    GameAudio.syncMusic();
    if (widget.online) {
      _loadOnlineCount();
      _loadDaily(autoShow: true);
      _flushPendingOffline();
      _onlineTimer = Timer.periodic(
          const Duration(seconds: 15), (_) => _loadOnlineCount());
    }
  }

  @override
  void dispose() {
    _onlineTimer?.cancel();
    _floatCtrl.dispose();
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

  Future<void> _loadDaily({bool autoShow = false}) async {
    try {
      final status = await widget.api.dailyStatus();
      if (!mounted) return;
      setState(() => _dailyAvail = status.available);
      if (autoShow && status.available && !_dailyShownThisSession) {
        _dailyShownThisSession = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openDaily();
        });
      }
    } catch (_) {
      // Gift button still opens the dialog; it handles errors itself.
    }
  }

  Future<void> _openDaily() async {
    final claimed = await showDailyDialog(context, widget.api);
    if (!mounted) return;
    if (claimed == true) await _refreshMe();
    _loadDaily();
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

  Future<void> _nav(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen));
    if (mounted && widget.online) await _refreshMe();
  }

  Future<void> _open(Widget screen) => _nav(screen);

  void _openProfile(int publicId) {
    _open(ProfileScreen(
      api: widget.api,
      publicId: publicId,
      me: _me,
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
        await _open(OnlineMatchScreen(
          api: widget.api,
          matchId: matchId,
          me: _me,
          cfg: widget.cfg,
          onProfile: _openProfile,
          onRewarded: _refreshMe,
        ));
      } else {
        await _open(LobbyScreen(api: widget.api, me: _me, cfg: widget.cfg, onJoinMatch: _openOnlineMatch, onOpenProfile: _openProfile));
      }
      if (mounted && widget.online) await _refreshMe();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'in_lobby') {
        await _open(LobbyScreen(api: widget.api, me: _me, cfg: widget.cfg, onJoinMatch: _openOnlineMatch, onOpenProfile: _openProfile));
      } else {
        toastErr(errorFa(e.code));
      }
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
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

  void _handleLoggedOut() {
    final navigator = Navigator.of(context);
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => OnboardingScreen(
          api: widget.api,
          onDone: (me) {
            navigator.pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (_) => HomeScreen(
                  api: widget.api,
                  me: me,
                  cfg: widget.cfg,
                  online: true,
                ),
              ),
              (_) => false,
            );
          },
        ),
      ),
      (_) => false,
    );
  }

  void _openOnlineMatch(int matchId) {
    _open(OnlineMatchScreen(
      api: widget.api,
      matchId: matchId,
      me: _me,
      cfg: widget.cfg,
      onProfile: _openProfile,
      onRewarded: _refreshMe,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pct = _me.levelProgress.need > 0
        ? ((_me.levelProgress.into / _me.levelProgress.need) * 100)
            .clamp(0, 100)
        : 100.0;
    final ann = widget.cfg?.announcements.isNotEmpty == true
        ? widget.cfg!.announcements.first
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastBackPress != null &&
            now.difference(_lastBackPress!) <
                const Duration(seconds: 2)) {
          Navigator.of(context).pop();
        } else {
          _lastBackPress = now;
          toastOk('برای خروج، دکمه برگشت را دوباره بزنید');
        }
      },
      child: GameBackground(
        child: SafeArea(
          child: FadeIn(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 512),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _header(),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.only(top: 0),
                          child: Transform.translate(
                            offset: const Offset(0, -12),
                            child: Column(
                              children: [
                                _floatingLogo(),
                                if (_me.activeMatchId != null) ...[
                                  const SizedBox(height: 16),
                                  _activeMatchBanner(_me.activeMatchId!),
                                ],
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: 258,
                                  child: Column(
                                    children: [
                                      PlayButton(
                                        title: 'بازی آنلاین',
                                        sub: 'با بازیکنان واقعی',
                                        onlineVariant: true,
                                        onPressed: widget.online
                                            ? () {
                                                GameAudio.click();
                                                _open(OnlineSetupScreen(
                                                  api: widget.api,
                                                  me: _me,
                                                  cfg: widget.cfg,
                                                  onMeChanged: (m) {
                                                    if (mounted) {
                                                      setState(() => _me = m);
                                                    }
                                                  },
                                                  onJoinMatch: _openOnlineMatch,
                                                  onOpenLobby: () => _open(
                                                      LobbyScreen(
                                                          api: widget.api,
                                                          me: _me,
                                                          cfg: widget.cfg,
                                                          onJoinMatch:
                                                              _openOnlineMatch,
                                                          onOpenProfile:
                                                              _openProfile)),
                                                ));
                                              }
                                            : null,
                                      ),
                                      const SizedBox(height: 14),
                                      PlayButton(
                                        title: 'بازی آفلاین',
                                        sub: 'مقابل هوش مصنوعی',
                                        onlineVariant: false,
                                        onPressed: () {
                                          GameAudio.click();
                                          _open(OfflineSetupScreen(
                                            api: widget.api,
                                            me: _me,
                                            cfg: widget.cfg,
                                            online: widget.online,
                                            onCoinsChanged: (c) {
                                              if (mounted) {
                                                setState(() =>
                                                    _me = _me.copyWith(coins: c));
                                              }
                                            },
                                            onStartMatch: (me, len, level) {
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      _offlineMatchRoute(
                                                          me, len, level),
                                                ),
                                              ).then((_) => _refreshMe());
                                            },
                                          ));
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                if (ann != null) ...[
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
                                      TextSpan(children: [
                                        TextSpan(
                                          text: ann.titleFa,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: GameColors.gold),
                                        ),
                                        TextSpan(
                                            text: ' — ${ann.bodyFa}',
                                            style: const TextStyle(
                                                color: Color(0xCCFFFFFF))),
                                      ]),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      _bottomNav(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _offlineMatchRoute(Me me, int len, dynamic level) {
    return OfflineMatchScreen(
      me: me,
      handsLength: len,
      level: level as AiLevel,
    );
  }

  Widget _floatingLogo() {
    return AnimatedBuilder(
      animation: _floatCtrl,
      builder: (_, child) {
        final t = Curves.easeInOut.transform(_floatCtrl.value);
        return Transform.translate(offset: Offset(0, -6 * t), child: child);
      },
      child: Image.asset(
        'assets/art/logo.webp',
        width: 270,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _header() {
    final pct = _me.levelProgress.need > 0
        ? ((_me.levelProgress.into / _me.levelProgress.need) * 100)
            .clamp(0, 100)
        : 100.0;
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // avatar column (88px)
            GestureDetector(
              onTap: () => _openProfile(_me.publicId),
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AvatarWidget(
                    avatar: _me.avatar, frame: _me.frame, size: 76),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _openProfile(_me.publicId),
                            child: Text(_me.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: GameColors.textMain)),
                          ),
                        ),
                        CoinsChip(
                          coins: _me.coins,
                          coinSize: 18,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                        ),
                      ],
                    ),
                    if (widget.online && _onlineCount != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF4ADE80),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                    color: Color(0xFF4ADE80), blurRadius: 6),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text('${faNum(_onlineCount!)} بازیکن آنلاین',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0x8CFFFFFF))),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0x59000000),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: GameColors.line),
                          ),
                          child: Text('سطح ${faNum(_me.level)}',
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: GameColors.gold)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: const Color(0x33FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                  color: const Color(0x40FFFFFF)),
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FractionallySizedBox(
                                widthFactor: pct / 100,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      begin: Alignment.centerLeft,
                                      end: Alignment.centerRight,
                                      colors: [
                                        Color(0xFFE8C767),
                                        Color(0xFFF3D77C)
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(999),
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
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            // gift + ad column (under avatar side)
            SizedBox(
              width: 88,
              child: Column(
                children: [
                  CircleIconButton(
                    onPressed: widget.online ? _openDaily : null,
                    ping: _dailyAvail,
                    child: const Text('🎁',
                        style: TextStyle(fontSize: 20, height: 1)),
                  ),
                  const SizedBox(height: 8),
                  RewardedAdButton(
                    api: widget.api,
                    placement: 'home',
                    cfg: widget.cfg,
                    compact: true,
                    onRewarded: _refreshMe,
                  ),
                ],
              ),
            ),
            const Spacer(),
            // bell + gear column (end side)
            Column(
              children: [
                CircleIconButton(
                  onPressed: () => _open(NotificationsScreen(
                    api: widget.api,
                    onJoinLobby: _joinLobbyById,
                    onOpenProfile: _openProfile,
                  )),
                  badge: _unread,
                  child: const Text('🔔',
                      style: TextStyle(fontSize: 20, height: 1)),
                ),
                const SizedBox(height: 8),
                CircleIconButton(
                  onPressed: () => _open(SettingsScreen(
                    api: widget.api,
                    me: _me,
                    online: widget.online,
                    onMeChanged: (m) {
                      if (mounted) setState(() => _me = m);
                    },
                    onLoggedOut: _handleLoggedOut,
                  )),
                  child: const Text('⚙️',
                      style: TextStyle(fontSize: 20, height: 1)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _activeMatchBanner(int matchId) {
    return GestureDetector(
      onTap: () => _openOnlineMatch(matchId),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: panelDecoration(highlighted: true),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                color: Color(0xFF5FE39B),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('یک بازی در جریان دارید',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            ),
            GameButton.gold(
              onPressed: () => _openOnlineMatch(matchId),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              minHeight: 0,
              fontSize: 14,
              child: const Text('بازگشت به بازی'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomNav() {
    final items = [
      ('🛍️', 'فروشگاه', () {
        _open(StoreScreen(
          api: widget.api,
          me: _me,
          cfg: widget.cfg,
          onMeChanged: (m) {
            if (mounted) setState(() => _me = m);
          },
        ));
      }),
      ('👥', 'دوستان', () {
        _open(FriendsScreen(
          api: widget.api,
          onOpenProfile: _openProfile,
          onJoinLobby: _joinLobbyById,
        ));
      }),
      ('🏆', 'رتبه‌بندی', () {
        _open(LeaderboardScreen(
          api: widget.api,
          me: _me,
          onOpenProfile: _openProfile,
        ));
      }),
    ];
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              for (final (icon, label, onTap) in items) ...[
                Expanded(
                  child: _TabButton(
                    icon: icon,
                    label: label,
                    enabled: widget.online,
                    onTap: onTap,
                  ),
                ),
                if (label != 'رتبه‌بندی') const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        PositionedDirectional(
          bottom: 112,
          end: 0,
          child: GestureDetector(
            onTap: () {
              GameAudio.click();
              showRulesDialog(context);
            },
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0x99000000),
                shape: BoxShape.circle,
                border: Border.all(color: GameColors.gold, width: 2),
              ),
              child: const Text('؟',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: GameColors.gold)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Web .tab-btn: walnut gradient card, gold medallion icon, 12px label.
class _TabButton extends StatefulWidget {
  final String icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _TabButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      transform: Matrix4.translationValues(0, _pressed ? 3 : 0, 0),
      padding: const EdgeInsets.fromLTRB(6, 9, 6, 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF74A2B18), Color(0xFA1C0F08)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: GameColors.line),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF170B04),
              offset: Offset(0, _pressed ? 1 : 4),
              blurRadius: 0),
          const BoxShadow(
              color: Color(0x6B000000),
              blurRadius: 8,
              offset: Offset(0, 9)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(0, -0.44),
                radius: 1.1,
                colors: [Color(0x6BF7D27C), Color(0x477A4E1A)],
                stops: [0, 0.72],
              ),
              border: Border.all(
                  color: GameColors.gold.withAlpha(153), width: 1.5),
            ),
            child: Text(widget.icon,
                style: const TextStyle(fontSize: 20, height: 1)),
          ),
          const SizedBox(height: 5),
          Text(widget.label,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: Color(0xFFF9E6B4),
                  shadows: [
                    Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 1)),
                  ])),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: widget.enabled ? () => setState(() => _pressed = false) : null,
      onTap: widget.enabled
          ? () {
              GameAudio.click();
              widget.onTap();
            }
          : null,
      child: Opacity(opacity: widget.enabled ? 1 : 0.45, child: content),
    );
  }
}
