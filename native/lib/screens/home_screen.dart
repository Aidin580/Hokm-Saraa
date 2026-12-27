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
import '../core/strings.dart';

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

  HomeScreen({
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
    duration: Duration(milliseconds: 2000),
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
          Duration(seconds: 15), (_) => _loadOnlineCount());
    }
    // Decode the big table artworks up front so the first match
    // entry never stutters while a 1080x1920 image decodes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final a in const [
        'assets/tables/offline.webp',
        'assets/tables/online_3.webp',
        'assets/tables/online_5.webp',
        'assets/tables/online_7.webp',
      ]) {
        precacheImage(AssetImage(a), context);
      }
    });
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
    // Refresh even when the dialog was dismissed by barrier/X
    // tap right after a successful claim (claimed == null):
    // in that race the pop result is lost, but the coins moved.
    if (claimed != false) await _refreshMe();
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
    // Real popup over the page (not a page route): the content behind
    // stays visible under a slight dim; tap outside dismisses.
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'profile',
      barrierColor: const Color(0x33000000),
      transitionDuration: const Duration(milliseconds: 280),
      transitionBuilder: (ctx, anim, _, child) {
        final curved =
            CurvedAnimation(parent: anim, curve: Cubic(0.2, 0.9, 0.3, 1.2));
        return Opacity(
          opacity: anim.value.clamp(0, 1),
          child: Transform.scale(scale: 0.85 + 0.15 * curved.value, child: child),
        );
      },
      pageBuilder: (ctx, _, __) => ProfileScreen(
        api: widget.api,
        publicId: publicId,
        me: _me,
        onMeChanged: (m) {
          if (mounted) setState(() => _me = m);
        },
      ),
    );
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
    )).then((_) {
      // Returning from a match (finished, left, or errored out
      // of a dead one) must re-sync the profile so a cleared
      // activeMatchId drops the resume banner immediately
      // instead of looping error -> home -> banner forever.
      if (mounted && widget.online) _refreshMe();
    });
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final pct = _me.levelProgress.need > 0
        ? ((_me.levelProgress.into / _me.levelProgress.need) * 100)
            .clamp(0, 100)
        : 100.0;
    final ann = widget.cfg?.announcements.isNotEmpty == true
        ? widget.cfg!.announcements.first
        : null;
    // Short windows (small phones / Android freeform popup): tighten
    // the scroll-area gaps so more of the column fits without
    // scrolling. Widths are handled per-widget (logo, buttons).
    final compact = MediaQuery.of(context).size.height < 640;
    final btnCompact =
        compact || MediaQuery.of(context).size.width < 340;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastBackPress != null &&
            now.difference(_lastBackPress!) <
                Duration(seconds: 2)) {
          Navigator.of(context).pop();
        } else {
          _lastBackPress = now;
          toastOk(s('press_back_exit'));
        }
      },
      child: GameBackground(
        child: SafeArea(
          child: FadeIn(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 512),
                child: Padding(
                  padding: EdgeInsets.all(compact ? 10 : 16),
                  child: Column(
                    children: [
                      _header(),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.only(top: 0),
                          // No paint-time translate on scroll
                          // content: it shifted painting 12dp away
                          // from layout, so buttons clipped early
                          // at the viewport edges while scrolling.
                          child: Column(
                              children: [
                                _floatingLogo(),
                                if (_me.activeMatchId != null) ...[
                                  SizedBox(height: compact ? 8 : 16),
                                  _activeMatchBanner(_me.activeMatchId!),
                                ],
                                SizedBox(height: compact ? 8 : 16),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 258),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: Column(
                                    children: [
                                      PlayButton(
                                        title: s('playOnline'),
                                        sub: s('playOnlineSub'),
                                        onlineVariant: true,
                                        compact: btnCompact,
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
                                      SizedBox(height: compact ? 10 : 14),
                                      PlayButton(
                                        title: s('playOffline'),
                                        sub: s('playOfflineSub'),
                                        onlineVariant: false,
                                        compact: btnCompact,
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
                                ),
                                if (ann != null) ...[
                                  SizedBox(height: compact ? 8 : 16),
                                  Container(
                                    width: double.infinity,
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: Color(0x4D000000),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Text.rich(
                                      TextSpan(children: [
                                        TextSpan(
                                          text: ann.titleFa,
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: GameColors.gold),
                                        ),
                                        TextSpan(
                                            text: ' — ${ann.bodyFa}',
                                            style: TextStyle(
                                                color: Color(0xCCFFFFFF))),
                                      ]),
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                        ),
                      ),
                      _bottomNav(),
                      // Anchored banner strip BELOW the tab bar: as
                      // the last column child it reserves its 58dp
                      // here while filled, pushing tabs/content up;
                      // the native banner (bottom margin = system
                      // inset + 16dp outer padding) fills the strip
                      // with zero overlap.
                      BannerAdSlot(bottomOffset: 16),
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
    final dpr = MediaQuery.of(context).devicePixelRatio;
    // Responsive logo width: cap by window width (narrow/freeform
    // windows) and by window height (short windows) instead of a
    // fixed 270dp that overflowed small popup windows.
    final mq = MediaQuery.sizeOf(context);
    var logoW = mq.width * 0.72;
    if (logoW > 270) logoW = 270;
    final hCap = mq.height < 640 ? mq.height * 0.26 : mq.height * 0.45;
    if (logoW > hCap) logoW = hCap;
    return AnimatedBuilder(
      animation: _floatCtrl,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_floatCtrl.value);
        // Snap the float offset to whole physical pixels: fractional
        // offsets resampled the detailed logo every frame, which
        // read as grainy shimmer while it drifted up/down.
        final dy = (-6 * t * dpr).round() / dpr;
        return Transform.translate(offset: Offset(0, dy), child: child);
      },
      // RepaintBoundary isolates the floated layer's raster cache.
      // cacheWidth decodes once at display size instead of the 900px
      // master: a match churns ~50 card textures through the image
      // cache and evicts the logo, and re-decoding + high-quality
      // filtering of the full-res texture under the per-frame float
      // transform painted as a burst of grain/noise on return home.
      // gaplessPlayback keeps the old texture on screen while any
      // re-decode runs, so worst case is a kept frame, never garbage.
      child: RepaintBoundary(
        child: Image.asset(
          'assets/art/logo.webp',
          width: logoW,
          cacheWidth: (logoW * dpr).round(),
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => SizedBox.shrink(),
        ),
      ),
    );
  }

  Widget _header() {
    final pct = _me.levelProgress.need > 0
        ? ((_me.levelProgress.into / _me.levelProgress.need) * 100)
            .clamp(0, 100)
        : 100.0;
    final narrow = MediaQuery.sizeOf(context).width < 340;
    final shortH = MediaQuery.sizeOf(context).height < 640;
    // Icon buttons as locals so _header can lay them out as two
    // columns (tall windows) or one row (short windows).
    final giftBtn = CircleIconButton(
      onPressed: widget.online ? _openDaily : null,
      ping: _dailyAvail,
      child: Text('🎁', style: TextStyle(fontSize: 20, height: 1)),
    );
    final adBtn = RewardedAdButton(
      api: widget.api,
      placement: 'home',
      cfg: widget.cfg,
      compact: true,
      onRewarded: _refreshMe,
    );
    final bellBtn = CircleIconButton(
      onPressed: () => _open(NotificationsScreen(
        api: widget.api,
        onJoinLobby: _joinLobbyById,
        onOpenProfile: _openProfile,
      )),
      badge: _unread,
      child: Text('🔔', style: TextStyle(fontSize: 20, height: 1)),
    );
    final gearBtn = CircleIconButton(
      onPressed: () => _open(SettingsScreen(
        api: widget.api,
        me: _me,
        online: widget.online,
        onMeChanged: (m) {
          if (mounted) setState(() => _me = m);
        },
        onLoggedOut: _handleLoggedOut,
      )),
      child: Text('⚙️', style: TextStyle(fontSize: 20, height: 1)),
    );
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // avatar column (80px; the gap before the texts leaves
            // them breathing room next to the avatar, and the level
            // bar below flexes all the way to the left edge)
            GestureDetector(
              onTap: () => _openProfile(_me.publicId),
              child: Padding(
                padding: EdgeInsets.only(top: 8),
                child: AvatarWidget(
                    avatar: _me.avatar,
                    frame: _me.frame,
                    size: (narrow || shortH) ? 56 : 80),
              ),
            ),
            SizedBox(width: (narrow || shortH) ? 12 : 22),
            Expanded(
              child: Padding(
                // texts nudged left (wider gap above) and up 3px
                padding: EdgeInsets.fromLTRB(0, 3, 0, 6),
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
                                style: TextStyle(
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
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                        ),
                      ],
                    ),
                    if (widget.online && _onlineCount != null) ...[
                      SizedBox(height: 6),
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: Color(0xFF4ADE80),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                    color: Color(0xFF4ADE80), blurRadius: 6),
                              ],
                            ),
                          ),
                          SizedBox(width: 6),
                          Text(sf('players_online', [faNum(_onlineCount!)]),
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0x8CFFFFFF))),
                        ],
                      ),
                    ],
                    SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: Color(0x59000000),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: GameColors.line),
                          ),
                          child: Text(sf('level_n', [faNum(_me.level)]),
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: GameColors.gold)),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: Color(0x33FFFFFF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                  color: Color(0x40FFFFFF)),
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FractionallySizedBox(
                                widthFactor: pct / 100,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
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
        SizedBox(height: shortH ? 8 : 12),
        if (shortH)
          // Short windows: one row of icon buttons instead of two
          // stacked columns — saves ~52dp of fixed header height
          // so the scroll viewport keeps usable room (device
          // report: in freeform popups nothing shrank and the
          // play buttons were cut mid-scroll).
          Row(
            children: [
              giftBtn,
              SizedBox(width: 8),
              adBtn,
              Spacer(),
              bellBtn,
              SizedBox(width: 8),
              gearBtn,
            ],
          )
        else
          Row(
            children: [
              // gift + ad column (under avatar side): same 44px
              // CircleIconButton size as the bell/gear column.
              Column(
                children: [
                  giftBtn,
                  SizedBox(height: 8),
                  adBtn,
                ],
              ),
              Spacer(),
              // bell + gear column (end side)
              Column(
                children: [
                  bellBtn,
                  SizedBox(height: 8),
                  gearBtn,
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
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: panelDecoration(highlighted: true),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: Color(0xFF5FE39B),
                shape: BoxShape.circle,
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(s('activeMatch'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            ),
            GameButton.gold(
              onPressed: () => _openOnlineMatch(matchId),
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              minHeight: 0,
              fontSize: 14,
              child: Text(s('rejoin')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomNav() {
    final items = [
      ('🛍️', s('store'), () {
        _open(StoreScreen(
          api: widget.api,
          me: _me,
          cfg: widget.cfg,
          onMeChanged: (m) {
            if (mounted) setState(() => _me = m);
          },
        ));
      }),
      ('👥', s('friends'), () {
        _open(FriendsScreen(
          api: widget.api,
          onOpenProfile: _openProfile,
          onJoinLobby: _joinLobbyById,
        ));
      }),
      ('🏆', s('leaderboard'), () {
        _open(LeaderboardScreen(
          api: widget.api,
          me: _me,
          onOpenProfile: _openProfile,
        ));
      }),
    ];
    // Height includes the floating ? button's band: placed outside the
    // Stack's bounds it would paint (Clip.none) but never receive taps.
    // Short windows (freeform popups) get a compressed band so the
    // fixed header + nav never starve the scroll area to zero.
    final navH = MediaQuery.sizeOf(context).height < 640 ? 118.0 : 168.0;
    return SizedBox(
      height: navH,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          Padding(
          padding: EdgeInsets.only(bottom: 4),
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
                if (label != s('leaderboard')) SizedBox(width: 8),
              ],
            ],
          ),
        ),
        PositionedDirectional(
          bottom: navH - 56,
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
                color: Color(0x99000000),
                shape: BoxShape.circle,
                border: Border.all(color: GameColors.gold, width: 2),
              ),
              child: Text(s('ui_qmark'),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: GameColors.gold)),
            ),
          ),
        ),
        ],
      ),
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
    LangScope.of(context);
    final content = AnimatedContainer(
      duration: Duration(milliseconds: 120),
      transform: Matrix4.translationValues(0, _pressed ? 3 : 0, 0),
      padding: EdgeInsets.fromLTRB(6, 9, 6, 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF74A2B18), Color(0xFA1C0F08)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: GameColors.line),
        boxShadow: [
          BoxShadow(
              color: Color(0xFF170B04),
              offset: Offset(0, _pressed ? 1 : 4),
              blurRadius: 0),
          BoxShadow(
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
              gradient: RadialGradient(
                center: Alignment(0, -0.44),
                radius: 1.1,
                colors: [Color(0x6BF7D27C), Color(0x477A4E1A)],
                stops: [0, 0.72],
              ),
              border: Border.all(
                  color: GameColors.gold.withAlpha(153), width: 1.5),
            ),
            child: Text(widget.icon,
                style: TextStyle(fontSize: 20, height: 1)),
          ),
          SizedBox(height: 5),
          Text(widget.label,
              style: TextStyle(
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
