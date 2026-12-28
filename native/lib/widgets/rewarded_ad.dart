import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tapsell_plus/tapsell_plus.dart';

import '../core/ad_config.dart';
import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'ui_kit.dart';
import '../core/strings.dart';

/// Rewarded ad flow: POST /api/ads {placement,action:start} creates a
/// one-time nonce session on the server, then:
///  - with a configured zone (lib/core/ad_config.dart) the Tapsell
///    rewarded ad is requested and shown; `onAdRewarded` is the SDK's
///    earned-reward signal;
///  - sandbox server mode: the reward is confirmed via adComplete
///    (the server enforces min watch time + daily cap) — this is also
///    how the Tapsell TEST zones are exercised on device;
///  - server_callback mode: the client never credits itself; coins are
///    granted only by the verified network postback to /api/ads/callback
///    (see ad_config.dart for the go-live checklist), so we just wait a
///    moment for the postback to land and let the caller refresh.
/// If no ad can be loaded and the server is in sandbox mode, the old
/// countdown overlay is shown so the dev flow still works offline. A
/// skipped ad (impression happened, no reward) never falls back.
bool _rewardedBusy = false;

/// Guarded entry point: rapid double-taps used to spawn parallel
/// sessions/dialogs (seen on device as stacked error toasts).
Future<bool> showRewardedAd(
  BuildContext context,
  ApiClient api, {
  String placement = 'home',
  AppConfig? cfg,
}) async {
  if (_rewardedBusy) return false;
  _rewardedBusy = true;
  try {
    return await _showRewardedAdInner(context, api,
        placement: placement, cfg: cfg);
  } finally {
    _rewardedBusy = false;
  }
}

Future<bool> _showRewardedAdInner(
  BuildContext context,
  ApiClient api, {
  String placement = 'home',
  AppConfig? cfg,
}) async {
  Map<String, dynamic> session;
  try {
    session = await api.adStart(placement);
  } on ApiException catch (e) {
    GameAudio.error();
    toastErr(errorFa(e.code));
    return false;
  } catch (_) {
    toastErr(errorFa('network'));
    return false;
  }
  final mode = '${session['mode'] ?? 'sandbox'}';
  final nonce = '${session['nonce'] ?? ''}';
  final minSeconds = (session['minSeconds'] as num?)?.toInt() ??
      cfg?.adMinSeconds ??
      5;
  final reward = (session['reward'] as num?)?.toInt() ?? cfg?.adReward ?? 150;
  if (!context.mounted) return false;

  final startedAt = DateTime.now();
  int? baselineCoins;
  if (mode != 'sandbox') {
    try {
      baselineCoins = (await api.fetchMe()).me.coins;
    } catch (_) {}
  }

  final zoneId = AdConfig.rewardedZoneId;
  if (zoneId.isNotEmpty) {
    final result = await _showTapsellRewarded(zoneId);
    if (result.rewarded) {
      if (mode == 'sandbox') {
        // The server only honours completion after minSeconds from the
        // session start; a short test ad must not lose the reward.
        final elapsed = DateTime.now().difference(startedAt).inSeconds;
        if (elapsed < minSeconds) {
          await Future<void>.delayed(
              Duration(seconds: minSeconds - elapsed + 1));
        }
        try {
          await api.adComplete(nonce);
          return true;
        } catch (_) {
          return false;
        }
      }
      // Server-callback mode: wait (briefly) for the verified postback
      // credit to land so the caller's refresh shows the new balance.
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (baselineCoins == null) break;
        try {
          final me = (await api.fetchMe()).me;
          if (me.coins >= baselineCoins + reward) break;
        } catch (_) {}
      }
      return true;
    }
    if (result.impression) return false; // skipped mid-ad: no reward
    if (mode != 'sandbox') {
      GameAudio.error();
      toastAd(s('no_ad'));
      return false;
    }
    // No fill in sandbox: fall through to the dev overlay below.
  } else if (mode != 'sandbox') {
    GameAudio.error();
    toastAd(s('no_ad'));
    return false;
  }

  var credited = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Color(0xE6000000), // black/90
    builder: (ctx) => _AdOverlay(
      seconds: minSeconds + 1, // web counts minSeconds+1 total
      reward: reward,
      onComplete: () async {
        try {
          await api.adComplete(nonce);
          credited = true;
        } catch (_) {}
      },
    ),
  );
  return credited;
}

class _RewardedResult {
  final bool rewarded;
  final bool impression;

  const _RewardedResult({required this.rewarded, required this.impression});
}

Future<_RewardedResult> _showTapsellRewarded(String zoneId) async {
  // Tapsell Plus: request returns a responseId (empty/throws when
  // there is no fill); showing is by responseId with callbacks.
  String responseId;
  try {
    responseId = await TapsellPlus.instance.requestRewardedVideoAd(zoneId);
  } catch (_) {
    return const _RewardedResult(rewarded: false, impression: false);
  }
  if (responseId.isEmpty) {
    return const _RewardedResult(rewarded: false, impression: false);
  }
  var rewarded = false;
  var impression = false;
  final done = Completer<void>();
  void finish() {
    if (!done.isCompleted) done.complete();
  }

  try {
    await TapsellPlus.instance.showRewardedVideoAd(
      responseId,
      onOpened: (_) {
        impression = true;
      },
      onRewarded: (_) {
        rewarded = true;
      },
      onClosed: (_) {
        // The reward callback normally fires just before close; give
        // it a brief grace window so ordering quirks can't drop a
        // reward.
        Future.delayed(const Duration(milliseconds: 300), finish);
      },
      onError: (_) => finish(),
    );
  } catch (_) {
    finish();
  }
  // Never hang the tap forever if a callback is lost.
  try {
    await done.future.timeout(const Duration(minutes: 3));
  } catch (_) {}
  return _RewardedResult(rewarded: rewarded, impression: impression);
}

/// Compact variant used on Home (web RewardedAd compact): ghost pill.
class RewardedAdButton extends StatelessWidget {
  final ApiClient api;
  final String placement;
  final AppConfig? cfg;
  final VoidCallback? onRewarded;
  final bool compact;
  // Compact-mode icon box size (see CircleIconButton.size).
  final double? size;

  RewardedAdButton({
    super.key,
    required this.api,
    required this.placement,
    this.cfg,
    this.onRewarded,
    this.compact = false,
    this.size,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final run = () async {
      final ok = await showRewardedAd(context, api, placement: placement, cfg: cfg);
      if (ok) onRewarded?.call();
    };
    if (compact) {
      final sz = size ?? 44;
      return CircleIconButton(
        onPressed: run,
        size: sz,
        child: Text('🎬', style: TextStyle(fontSize: sz * 0.455, height: 1)),
      );
    }
    return GameButton.gold(
      onPressed: run,
      expand: true,
      child: Text(s('watch_ad_reward')),
    );
  }
}

/// Low-coins panel button variant (web: btn-gold full width).
class RewardedAdGoldButton extends StatelessWidget {
  final ApiClient api;
  final String placement;
  final AppConfig? cfg;
  final VoidCallback? onRewarded;

  RewardedAdGoldButton({
    super.key,
    required this.api,
    required this.placement,
    this.cfg,
    this.onRewarded,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    return GameButton.gold(
      expand: true,
      onPressed: () async {
        final ok = await showRewardedAd(context, api, placement: placement, cfg: cfg);
        if (ok) onRewarded?.call();
      },
      child: Text(s('watch_ad_reward')),
    );
  }
}

/// Route observer for [BannerAdSlot] (registered in main.dart): the
/// Tapsell banner is a native overlay on the Activity, so it must be
/// destroyed while another route covers the host screen and re-shown
/// when the host becomes visible again.
final adRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// Banner slot (Tapsell Plus standard banner 320x50): the native
/// banner is anchored at the bottom of the screen ([bottomOffset]
/// logical pixels above the bottom edge, on top of the system
/// inset), and this widget reserves a (58 + bottomOffset)dp strip
/// wherever it is placed in the layout while filled. Place it as
/// the LAST element (below the Home tab bar / as the
/// ScreenScaffold footer) so the strip pushes content up instead
/// of the banner overlapping it. The offset matters beyond
/// spacing: Tapsell's own "Ad" badge sits below the creative at
/// the banner's bottom-left, so a flush-bottom anchor (offset 0)
/// leaves it half-clipped by the screen edge (device report).
/// Collapses to nothing when no ad is filled.
class BannerAdSlot extends StatefulWidget {
  final double bottomOffset;

  const BannerAdSlot({super.key, this.bottomOffset = 0});

  @override
  State<BannerAdSlot> createState() => _BannerAdSlotState();
}

class _BannerAdSlotState extends State<BannerAdSlot> with RouteAware {
  String? _adId;
  bool _filled = false;
  bool _visible = false;
  bool _requesting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<dynamic>) {
      adRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    adRouteObserver.unsubscribe(this);
    final id = _adId;
    _adId = null;
    if (id != null) TapsellPlus.instance.destroyStandardBanner(id);
    super.dispose();
  }

  @override
  void didPush() {
    _visible = true;
    _show();
  }

  @override
  void didPopNext() {
    _visible = true;
    _show();
  }

  @override
  void didPushNext() {
    _visible = false;
    _hide();
  }

  @override
  void didPop() {
    _visible = false;
    _hide();
  }

  Future<void> _show() async {
    if (_requesting) return;
    _requesting = true;
    try {
      await _showInner();
    } finally {
      _requesting = false;
    }
  }

  Future<void> _showInner() async {
    if (_adId != null || AdConfig.bannerZoneId.isEmpty) return;
    // Tapsell Plus standard banner: request is callback-based and
    // hands back a responseId via onResponse.
    final completer = Completer<String?>();
    try {
      await TapsellPlus.instance.requestStandardBannerAd(
        AdConfig.bannerZoneId,
        TapsellPlusBannerType.BANNER_320x50,
        onResponse: (map) {
          if (!completer.isCompleted) {
            completer.complete(map['response_id']);
          }
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(null);
        },
      );
    } catch (_) {
      return;
    }
    String? responseId;
    try {
      responseId =
          await completer.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      return;
    }
    if (!mounted ||
        !_visible ||
        responseId == null ||
        responseId.isEmpty) {
      if (responseId != null && responseId.isNotEmpty) {
        TapsellPlus.instance.destroyStandardBanner(responseId);
      }
      return;
    }
    _adId = responseId;
    final mq = MediaQuery.of(context);
    final bottomPx = (mq.viewPadding.bottom + widget.bottomOffset) *
        mq.devicePixelRatio;
    try {
      await TapsellPlus.instance.showStandardBannerAd(
        responseId,
        TapsellPlusHorizontalGravity.BOTTOM,
        TapsellPlusVerticalGravity.CENTER,
        margin: EdgeInsets.only(bottom: bottomPx),
        onOpened: (_) {
          if (mounted) setState(() => _filled = true);
        },
        onError: (_) {
          if (mounted) setState(() => _filled = false);
        },
      );
    } catch (_) {
      return;
    }
    if (mounted) setState(() => _filled = true);
  }

  void _hide() {
    final id = _adId;
    _adId = null;
    if (id != null) TapsellPlus.instance.destroyStandardBanner(id);
    if (mounted && _filled) setState(() => _filled = false);
  }

  @override
  Widget build(BuildContext context) {
    // Strip = creative (50dp) + breathing room (8dp) + the lift
    // offset, so the raised native banner (badge included) never
    // overlaps the reserved area's top edge.
    return SizedBox(height: _filled ? 58 + widget.bottomOffset : 0);
  }
}

class _AdOverlay extends StatefulWidget {
  final int seconds;
  final int reward;
  final Future<void> Function() onComplete;

  const _AdOverlay({
    required this.seconds,
    required this.reward,
    required this.onComplete,
  });

  @override
  State<_AdOverlay> createState() => _AdOverlayState();
}

class _AdOverlayState extends State<_AdOverlay> {
  int _left = 0;
  bool _done = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _left = widget.seconds;
    GameAudio.coin();
    _timer = Timer.periodic(Duration(seconds: 1), (_) async {
      if (!mounted) return;
      if (_left > 1) {
        setState(() => _left--);
      } else {
        _timer?.cancel();
        setState(() {
          _left = 0;
          _done = true;
        });
        await widget.onComplete();
        if (!mounted) return;
        GameAudio.coin();
        toastOk(sf('plus_coins', [faNum(widget.reward)]));
        safePop(context);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final tvF = (sheetW * 0.144).clamp(44.0, 56.0);
    final labF = (sheetW * 0.036).clamp(12.0, 14.0);
    final numF = (sheetW * 0.051).clamp(16.0, 20.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: Color(0xE6000000)),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('📺', style: TextStyle(fontSize: tvF)),
              SizedBox(height: 12),
              Text(sf('reward_in', [faNum(widget.seconds)]),
                  style: TextStyle(fontSize: labF, color: Colors.white70)),
              SizedBox(height: 8),
              Text(faNum(_left),
                  style: TextStyle(
                      fontSize: numF,
                      fontWeight: FontWeight.bold,
                      color: GameColors.gold)),
            ],
          ),
        ),
      ],
    );
  }
}
