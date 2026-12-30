import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/game_background.dart';
import '../widgets/rewarded_ad.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

class _LeagueDef {
  final int length;
  final String nameKey;
  final String asset;
  final int defaultFee;
  final int defaultReward;
  final int defaultXp;

  const _LeagueDef({
    required this.length,
    required this.nameKey,
    required this.asset,
    required this.defaultFee,
    required this.defaultReward,
    required this.defaultXp,
  });
}

const _leagues = <_LeagueDef>[
  _LeagueDef(
    length: 3,
    nameKey: 'league_3',
    asset: 'assets/art/league_ghahvechi.webp',
    defaultFee: 100,
    defaultReward: 150,
    defaultXp: 50,
  ),
  _LeagueDef(
    length: 5,
    nameKey: 'league_5',
    asset: 'assets/art/league_louti.webp',
    defaultFee: 200,
    defaultReward: 350,
    defaultXp: 90,
  ),
  _LeagueDef(
    length: 7,
    nameKey: 'league_7',
    asset: 'assets/art/league_pahlevoon.webp',
    defaultFee: 300,
    defaultReward: 550,
    defaultXp: 130,
  ),
];

/// Online leagues carousel: three floating coffeehouse-themed league cards
/// (Ghahvechi / Louti / Pahlevoon) with fixed entry fees and win rewards.
class OnlineSetupScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final void Function(Me me) onMeChanged;
  final void Function(int matchId) onJoinMatch;
  final VoidCallback onOpenLobby;

  OnlineSetupScreen({
    super.key,
    required this.api,
    required this.me,
    required this.cfg,
    required this.onMeChanged,
    required this.onJoinMatch,
    required this.onOpenLobby,
  });

  @override
  State<OnlineSetupScreen> createState() => _OnlineSetupScreenState();
}

class _OnlineSetupScreenState extends State<OnlineSetupScreen>
    with SingleTickerProviderStateMixin {
  late final PageController _pageCtrl;
  late final AnimationController _enterCtrl;
  late final Animation<double> _cardEnter;
  late final Animation<double> _ctaEnter;
  int _index = 0;
  bool _busy = false;
  late Me _me;

  @override
  void initState() {
    super.initState();
    _me = widget.me;
    _pageCtrl = PageController(viewportFraction: 0.76, initialPage: 0);
    _enterCtrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 520),
    );
    _cardEnter = CurvedAnimation(
      parent: _enterCtrl,
      curve: Interval(0.0, 0.78, curve: Curves.easeOutCubic),
    );
    _ctaEnter = CurvedAnimation(
      parent: _enterCtrl,
      curve: Interval(0.24, 1.0, curve: Curves.easeOutCubic),
    );
    _enterCtrl.forward();
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  bool get _restricted =>
      (_me.onlineBanUntil?.isNotEmpty ?? false) ||
      (_me.restrictedUntil?.isNotEmpty ?? false);

  _LeagueDef get _current => _leagues[_index];

  int _feeFor(_LeagueDef lg) =>
      widget.cfg?.entryFee['${lg.length}'] ?? lg.defaultFee;

  int _rewardFor(_LeagueDef lg) =>
      widget.cfg?.winReward['${lg.length}'] ?? lg.defaultReward;

  int _xpFor(_LeagueDef lg) =>
      widget.cfg?.xpWin['${lg.length}'] ?? lg.defaultXp;

  void _step(int delta) {
    final next = (_index + delta).clamp(0, _leagues.length - 1);
    if (next == _index) return;
    GameAudio.tap();
    _pageCtrl.animateToPage(
      next,
      duration: Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _join(String action, int length) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.api
          .lobbyAction({'action': action, 'length': length});
      try {
        final result = await widget.api.fetchMe();
        if (mounted) setState(() => _me = result.me);
        widget.onMeChanged(result.me);
      } catch (_) {}
      if (!mounted) return;
      final matchId = (r['matchId'] as num?)?.toInt();
      if (matchId != null) {
        widget.onJoinMatch(matchId);
      } else {
        widget.onOpenLobby();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'in_lobby') {
        widget.onOpenLobby();
      } else if (e.code == 'in_match') {
        final mid = (e.data['matchId'] as num?)?.toInt();
        if (mid != null) widget.onJoinMatch(mid);
      } else {
        GameAudio.error();
        toastErr(errorFa(e.code));
      }
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
    if (mounted) setState(() => _busy = false);
  }

  String _restrictedDate() {
    final raw = _me.onlineBanUntil ?? _me.restrictedUntil ?? '';
    final d = parseServerDate(raw);
    return d == null ? '' : faDateTime(d);
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final cfg = widget.cfg;
    final size = MediaQuery.sizeOf(context);
    final sheetW = size.width;
    final sheetH = size.height;

    final lg = _current;
    final fee = _feeFor(lg);
    final can = _me.coins >= fee && !_restricted;

    // Responsive card height that fits comfortably without scrolling on standard phones
    final cardH = (sheetH * 0.48).clamp(320.0, 440.0);
    final btnF = (sheetW * 0.042).clamp(14.0, 17.0);
    final subBtnF = (sheetW * 0.034).clamp(12.0, 14.0);

    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('onlineTables'),
          onBack: () => safePop(context),
          right: CoinsChip(coins: _me.coins),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_restricted) ...[
                Container(
                  margin: EdgeInsets.only(bottom: 10),
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Color(0xFF5B1D1D),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    sf('n_online_restricted', [_restrictedDate()]),
                    style: TextStyle(
                        fontSize: (sheetW * 0.034).clamp(12.0, 14.0)),
                  ),
                ),
              ],
              // Floating 3-card carousel with smooth entrance + 3D perspective swipe
              AnimatedBuilder(
                animation: _cardEnter,
                builder: (context, child) {
                  final v = _cardEnter.value;
                  return Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(0, (1 - v) * 24),
                      child: Transform.scale(
                        scale: 0.94 + (v * 0.06),
                        child: child,
                      ),
                    ),
                  );
                },
                child: SizedBox(
                  height: cardH,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      PageView.builder(
                        controller: _pageCtrl,
                        physics: BouncingScrollPhysics(),
                        itemCount: _leagues.length,
                        onPageChanged: (i) {
                          GameAudio.tap();
                          setState(() => _index = i);
                        },
                        itemBuilder: (context, i) {
                          return AnimatedBuilder(
                            animation: _pageCtrl,
                            builder: (context, child) {
                              double page = _index.toDouble();
                              if (_pageCtrl.position.haveDimensions) {
                                page = _pageCtrl.page ?? _index.toDouble();
                              }
                              final diff = (page - i).clamp(-1.0, 1.0);
                              final dist = diff.abs();
                              final scale = 1.0 - (dist * 0.12);
                              final opacity = 1.0 - (dist * 0.36);
                              final dy = dist * 14.0;
                              final tilt = Matrix4.identity()
                                ..setEntry(3, 2, 0.0011)
                                ..rotateY(diff * 0.20);
                              return Transform.translate(
                                offset: Offset(0, dy),
                                child: Transform(
                                  alignment: Alignment.center,
                                  transform: tilt,
                                  child: Transform.scale(
                                    scale: scale,
                                    child: Opacity(
                                      opacity: opacity,
                                      child: child,
                                    ),
                                  ),
                                ),
                              );
                            },
                            child: Center(
                              child: _leagueCard(_leagues[i], i == _index),
                            ),
                          );
                        },
                      ),
                      // Prev arrow
                      if (_index > 0)
                        PositionedDirectional(
                          start: 0,
                          child: _navArrow(
                            icon: Icons.chevron_left_rounded,
                            onTap: () => _step(-1),
                          ),
                        ),
                      // Next arrow
                      if (_index < _leagues.length - 1)
                        PositionedDirectional(
                          end: 0,
                          child: _navArrow(
                            icon: Icons.chevron_right_rounded,
                            onTap: () => _step(1),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 10),
              // Dot indicators
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < _leagues.length; i++)
                    GestureDetector(
                      onTap: () {
                        GameAudio.tap();
                        _pageCtrl.animateToPage(
                          i,
                          duration: Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        );
                      },
                      child: AnimatedContainer(
                        duration: Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        margin: EdgeInsets.symmetric(horizontal: 4),
                        width: i == _index ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: i == _index
                              ? GameColors.gold
                              : Color(0x55FFFFFF),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: 16),
              // Staggered CTA entrance
              AnimatedBuilder(
                animation: _ctaEnter,
                builder: (context, child) {
                  final v = _ctaEnter.value;
                  return Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(0, (1 - v) * 18),
                      child: child,
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Primary Start CTA with smooth fee cross-fade
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 18),
                      child: GameButton.gold(
                        expand: true,
                        minHeight: (sheetW * 0.135).clamp(48.0, 56.0),
                        fontSize: btnF,
                        onPressed: (can && !_busy)
                            ? () => _join('quick', lg.length)
                            : null,
                        child: AnimatedSwitcher(
                          duration: Duration(milliseconds: 200),
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: Offset(0, 0.2),
                                end: Offset.zero,
                              ).animate(anim),
                              child: child,
                            ),
                          ),
                          child: Row(
                            key: ValueKey(lg.length),
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(sf('start_with_fee', [faNum(fee)])),
                              SizedBox(width: 6),
                              CoinIcon(size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 10),
                    // Secondary: Play with friends / Create lobby
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 18),
                      child: GameButton.dark(
                        expand: true,
                        minHeight: (sheetW * 0.112).clamp(40.0, 46.0),
                        fontSize: subBtnF,
                        onPressed: (can && !_busy)
                            ? () => _join('create', lg.length)
                            : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.group_add_rounded,
                                size: 18, color: GameColors.gold),
                            SizedBox(width: 8),
                            Text(s('play_with_friends')),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_me.coins < fee && cfg != null) ...[
                SizedBox(height: 12),
                PopIn(
                  child: Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Color(0x40000000),
                      borderRadius: BorderRadius.circular(16),
                      border:
                          Border.all(color: GameColors.gold.withAlpha(102)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          sf('low_coins_ad', [faNum(cfg.adReward)]),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: (sheetW * 0.031).clamp(10.5, 12.0),
                              color: Color(0xBFFFFFFF),
                              height: 1.7),
                        ),
                        SizedBox(height: 8),
                        RewardedAdGoldButton(
                          api: widget.api,
                          placement: 'lowcoins',
                          cfg: cfg,
                          onRewarded: () async {
                            try {
                              final result = await widget.api.fetchMe();
                              if (mounted) setState(() => _me = result.me);
                              widget.onMeChanged(result.me);
                            } catch (_) {}
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              SizedBox(height: 12),
              Text(
                s('fillAI'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: (sheetW * 0.030).clamp(10.5, 12.0),
                  color: Color(0x88FFFFFF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navArrow({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xB821120A),
            border: Border.all(
              color: GameColors.gold.withAlpha(165),
              width: 1.3,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Icon(icon, color: GameColors.gold, size: 26),
        ),
      ),
    );
  }

  Widget _leagueCard(_LeagueDef lg, bool active) {
    final reward = _rewardFor(lg);
    final xp = _xpFor(lg);

    return AspectRatio(
      aspectRatio: 640 / 1000,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: active
                  ? Color(0x66D49B38)
                  : Color(0x70000000),
              blurRadius: active ? 22 : 12,
              spreadRadius: active ? 1 : 0,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final h = box.maxHeight;
            final titleF = (w * 0.088).clamp(16.0, 24.0);
            final targetF = (w * 0.056).clamp(11.5, 15.0);
            final rewardF = (w * 0.062).clamp(12.5, 16.5);

            return Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  lg.asset,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
                // Top wooden plaque: League name
                Positioned(
                  top: h * 0.040,
                  left: w * 0.14,
                  right: w * 0.14,
                  height: h * 0.078,
                  child: Center(
                    child: Text(
                      s(lg.nameKey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: titleF,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFFDE68A),
                        shadows: [
                          Shadow(
                            color: Color(0xE6000000),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Bottom damask panel: Win condition + Rewards
                Positioned(
                  top: h * 0.745,
                  left: w * 0.095,
                  right: w * 0.095,
                  height: h * 0.205,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Win condition pill
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: w * 0.05,
                          vertical: h * 0.008,
                        ),
                        decoration: BoxDecoration(
                          color: Color(0x66000000),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: GameColors.gold.withAlpha(130),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          sf('win_target', [faNum(lg.length)]),
                          style: TextStyle(
                            fontSize: targetF,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFFDF3D0),
                          ),
                        ),
                      ),
                      SizedBox(height: h * 0.018),
                      // Rewards row: Coins + XP
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _rewardChip(
                            icon: CoinIcon(size: (w * 0.07).clamp(15.0, 20.0)),
                            label: '+${faNum(reward)}',
                            fontSize: rewardF,
                            color: Color(0xFFFACC15),
                          ),
                          _rewardChip(
                            icon: Icon(
                              Icons.star_rounded,
                              size: (w * 0.075).clamp(16.0, 21.0),
                              color: Color(0xFFFBBF24),
                            ),
                            label: '+${faNum(xp)} XP',
                            fontSize: rewardF,
                            color: Color(0xFFFDE68A),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _rewardChip({
    required Widget icon,
    required String label,
    required double fontSize,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Color(0x55000000),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              color: color,
              shadows: [
                Shadow(
                  color: Colors.black87,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
