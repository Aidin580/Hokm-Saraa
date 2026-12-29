import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/bazaar_pay.dart';
import '../core/myket_pay.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/game_cards.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';
import '../core/store_config.dart';

/// Store (web Store.tsx): bazaar heading + balance, items/packs/bundles
/// tabs, type chips, item cards with rarity pills, preview modal.
class StoreScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final ValueChanged<Me> onMeChanged;

  StoreScreen({
    super.key,
    required this.api,
    required this.me,
    this.cfg,
    required this.onMeChanged,
  });

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

Map<String, String> get _typeLabels => <String, String>{
  'avatar': s('avatars'),
  'frame': s('frames'),
  'cardback': s('cardBacks'),
  'badge': s('badges'),
};

Map<String, String> get _rarityFa => <String, String>{
  'common': s('rarity_common'),
  'rare': s('rarity_rare'),
  'epic': s('rarity_epic'),
  'legendary': s('rarity_legendary'),
};

/// Boastful one-liners for the special-bundle contents popup
/// (fa/en); keyed by item id.
const _bundleDesc = <String, (String, String)>{
  'av_shah': (
    'پادشاه پادشاهان؛ وقتی سایه‌اش روی میز می‌افتد، حکم دست اوست.',
    'King of Kings — when his shadow falls on the table, the trump is his.'
  ),
  'fr_shah': (
    'شمشیر از نیام کشیده و پرچم برافراشته؛ قاب میدان جنگ، نه قاب آلبوم.',
    'Sword drawn, banner raised — a war-frame, not an album frame.'
  ),
  'cb_shah': (
    'پشت‌ورقی از جنس تاج و تخت؛ هر ورق، یک فرمان سلطنتی.',
    'A card back forged from the throne itself — every card, a royal decree.'
  ),
  'bd_shah': (
    'عقاب دربار که سایه‌اش روی همه میزهای قهوه‌خانه افتاده.',
    "The court's eagle — its shadow falls over every cafe table."
  ),
  'av_pari': (
    'از باغ افسانه‌ها آمده؛ لبخندش یعنی دستت پر از برگ برنده است.',
    'Straight out of legend — her smile means your hand is full of winners.'
  ),
  'fr_pari': (
    'قابی از شکوفه‌های جادویی که دور هر عکس، بهار می‌رویاند.',
    'A frame of magic blossoms that grows spring around any portrait.'
  ),
  'cb_pari': (
    'پشت‌ورقی که بوی گل و جادو می‌دهد؛ ورق‌ها خودشون عاشق بازی‌اند.',
    'A card back that smells of flowers and magic — the cards love to play.'
  ),
  'bd_pari': (
    'پروانه‌ای که دور میز می‌چرخد و شانس را روی شانه‌ات می‌نشاند.',
    'A butterfly that circles the table and lands luck on your shoulder.'
  ),
};

class _StoreScreenState extends State<StoreScreen> {
  String _tab = 'items'; // items | packs | bundles
  String _type = 'avatar';
  Set<String> _owned = {};
  ShopItem? _sel;
  late Me _me;

  Set<String> get _equipped => {
        _me.avatar,
        _me.frame,
        _me.cardBack,
        ..._me.badges,
      };

  // Stage height per item type, sized to the preview's *visual*
  // bounds + padding: a framed portrait's outer diameter is up to
  // ~1.71x its nominal size and the rotated card pair ~1.05x its
  // box height, so frame/cardback stages (and cards) must grow
  // with the artwork instead of the art spilling over the borders.
  double _stageHeightFor(String type) =>
      (type == 'frame' || type == 'cardback') ? 172 : 120;

  @override
  void initState() {
    super.initState();
    _me = widget.me;
    // Seed owned from the equipped set: an equipped item is owned
    // by definition, so its card button renders "equipped" from
    // the first frame. Without this the button flashed the
    // Buy/Equip label for a moment until _load() landed, then
    // jumped to "equipped" (device report).
    _owned = {..._equipped};
    _load();
    // A purchase whose receipt never reached us (killed app, no network) is
    // still sitting in the user's Bazaar inventory — settle it on open.
    if (BazaarPay.wired) {
      unawaited(BazaarPay.sync(widget.api, _me.publicId));
    }
    if (MyketPay.wired) {
      unawaited(MyketPay.sync(widget.api, coinPacks.map((pc) => pc.id).toSet()));
    }
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.storeState();
      final owned = (r['owned'] as List?) ?? [];
      if (!mounted) return;
      setState(() => _owned = owned.map((e) => '$e').toSet());
    } catch (_) {}
  }

  Future<void> _refreshMe() async {
    try {
      final r = await widget.api.fetchMe();
      if (!mounted) return;
      setState(() => _me = r.me);
      widget.onMeChanged(r.me);
    } catch (_) {}
  }

  Future<void> _act(String action, ShopItem item, {VoidCallback? onDone}) async {
    try {
      await widget.api.storeAction(action, item.id);
      if (action == 'buy') {
        GameAudio.coin();
      } else {
        GameAudio.click();
      }
      await Future.wait([_refreshMe(), _load()]);
      if (action == 'buy' && mounted) toastOk(s('owned'));
      if (mounted) setState(() => _sel = null);
      onDone?.call();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) toastErr(errorFa(e.code));
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
  }

  bool _buying = false;

  /// Coin packs go through Café Bazaar when this build is wired for it; every
  /// other product (and every unwired build) stays on the coin-only server path.
  Future<void> _purchase(String productId) async {
    final isPack = coinPacks.any((pc) => pc.id == productId);
    if (isPack && (BazaarPay.wired || MyketPay.wired)) return _buyPack(productId);
    try {
      await widget.api
          .postJson('/api/store', {'action': 'purchase', 'productId': productId});
      await Future.wait([_refreshMe(), _load()]);
    } on ApiException catch (e) {
      if (mounted) toastErr(errorFa(e.code));
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
    }
  }

  Future<void> _buyPack(String productId) async {
    if (_buying) return;
    setState(() => _buying = true);
    final out = BazaarPay.wired
        ? await BazaarPay.buyPack(widget.api,
            productId: productId, payload: _me.publicId)
        : await MyketPay.buyPack(widget.api,
            productId: productId, payload: _me.publicId);
    if (!mounted) return;
    setState(() => _buying = false);
    if (out.credited) {
      GameAudio.coin();
      toastOk(s('pay_success'));
    } else if (out.reason == 'canceled') {
      toastAd(s('pay_canceled'));
    } else if (out.reason == 'unverified') {
      toastErr(s('pay_unverified'));
    } else {
      toastErr(s('pay_failed'));
    }
    await Future.wait([_refreshMe(), _load()]);
  }

  List<ShopItem> get _items {
    // Cheapest first, priciest last; bundle legendaries (no price) sit
    // below even epic reward-only items. Stable within equal keys.
    final list = catalog.where((i) => i.type == _type).toList();
    int key(ShopItem i) {
      if (i.price != null) return i.price!;
      if (i.bundleId != null) return 1 << 29;
      return switch (i.rarity) {
        'legendary' => 1 << 28,
        'epic' => (1 << 29) - 1,
        _ => 0,
      };
    }

    final idx = List<int>.generate(list.length, (i) => i)
      ..sort((x, y) {
        final c = key(list[x]).compareTo(key(list[y]));
        return c != 0 ? c : x.compareTo(y);
      });
    return [for (final i in idx) list[i]];
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Effective font scale (already clamped app-wide): grid cells
    // grow with it so card text never overflows its cell.
    final tsF = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 1.9)
        .toDouble();
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final chipF = (sheetW * 0.036).clamp(12.0, 14.0);
    final chipRowH = (sheetW * 0.092).clamp(30.0, 36.0);
    final selF = (sheetW * 0.028).clamp(9.5, 11.0);
    final cntF = (sheetW * 0.026).clamp(9.0, 10.0);
    final payF = (sheetW * 0.031).clamp(10.5, 12.0);
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('store'),
          onBack: () => safePop(context),
          right: CoinsChip(coins: _me.coins),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _heading(),
              SizedBox(height: 12),
              StoreTabsShell(
                child: Segmented<String>(
                  value: _tab,
                  options: [
                    ('items', s('items')),
                    ('packs', s('coinPacks')),
                    ('bundles', s('bundles')),
                  ],
                  onChange: (v) => setState(() => _tab = v),
                ),
              ),
              if (_tab == 'items') ...[
                SizedBox(height: 12),
                SizedBox(
                  height: chipRowH,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final t in _typeLabels.entries) ...[
                        GestureDetector(
                          onTap: () {
                            GameAudio.click();
                            setState(() => _type = t.key);
                          },
                          child: Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: _type == t.key
                                  ? GameColors.gold
                                  : Color(0x59000000),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: GameColors.line),
                            ),
                            child: Text(t.value,
                                style: TextStyle(
                                    fontSize: chipF,
                                    fontWeight: FontWeight.bold,
                                    color: _type == t.key
                                        ? Color(0xFF2A1D00)
                                        : GameColors.textMain)),
                          ),
                        ),
                        SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(2, 15, 2, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(s('selected_bundle'),
                          style: TextStyle(
                              fontSize: selF,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.44,
                              color: Color(0xFFE7C982))),
                      Text(sf('items_n', [faNum(_items.length)]),
                          style: TextStyle(
                              fontSize: cntF,
                              fontWeight: FontWeight.w600,
                              color: Color(0x66FFFFFF))),
                    ],
                  ),
                ),
                // Card height = per-type stage (sized to the preview's
                // visual bounds) + fixed name/button block (124), so
                // the container grows with the artwork and no empty
                // void is left below the buy button at any width.
                GridView.builder(
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  // Column count derives from the available width
                  // (2 on phones, more on wide/freeform windows)
                  // instead of a fixed count.
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: _stageHeightFor(_type) + 124 * tsF,
                  ),
                  itemCount: _items.length,
                  itemBuilder: (context, i) =>
                      RepaintBoundary(child: _itemCard(_items[i])),
                ),
              ],
              if (_tab == 'packs') ...[
                SizedBox(height: 12),
                GridView(
                  shrinkWrap: true,
                  physics: NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.0 / tsF,
                  ),
                  children: [
                    for (var i = 0; i < coinPacks.length; i++)
                      RepaintBoundary(child: _packCard(coinPacks[i], i)),
                  ],
                ),
                SizedBox(height: 12),
                Text(
                    (BazaarPay.wired || MyketPay.wired)
                        ? s(MyketPay.wired ? 'paymentsLiveMyket' : 'paymentsLive')
                        : s('paymentsOff'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: payF, color: Color(0x80FFFFFF))),
              ],
              if (_tab == 'bundles') ...[
                SizedBox(height: 12),
                for (final b in catalog.where((i) => i.type == 'bundle')) ...[
                  RepaintBoundary(child: _bundleCard(b)),
                  SizedBox(height: 12),
                ],
                Text(s('paymentsOff'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: payF, color: Color(0x80FFFFFF))),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading() {
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final eyeF = (sheetW * 0.023).clamp(8.0, 9.0);
    final titleF = (sheetW * 0.056).clamp(18.0, 22.0);
    final tagF = (sheetW * 0.028).clamp(9.5, 11.0);
    final coinsF = (sheetW * 0.038).clamp(12.5, 15.0);
    final coinsLabF = (sheetW * 0.021).clamp(7.5, 8.0);
    final coinS = (sheetW * 0.049).clamp(15.0, 19.0);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 17),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xF5472714), Color(0xF61D110B)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Color(0x61E2B863)),
        boxShadow: [
          BoxShadow(color: Color(0x70000000), blurRadius: 14, offset: Offset(0, 12)),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(StoreConfig.isBazaar ? 'HOKM SARAA · BAZAAR' : 'HOKM SARAA',
                    style: TextStyle(
                        fontSize: eyeF,
                        letterSpacing: 1.8,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFD6AD61))),
                SizedBox(height: 3),
                Text(s('store_title'),
                    style: TextStyle(
                        fontSize: titleF,
                        fontWeight: FontWeight.w900,
                        height: 1.35,
                        color: Color(0xFFF2D18A),
                        shadows: [
                          Shadow(
                              color: Color(0x88000000),
                              blurRadius: 8,
                              offset: Offset(0, 2)),
                        ])),
                SizedBox(height: 3),
                Opacity(
                  opacity: 0.72,
                  child: Text(s('store_tagline'),
                      style: TextStyle(fontSize: tagF, color: Color(0xFFE8D9BD))),
                ),
              ],
            ),
          ),
          Container(
            constraints: BoxConstraints(minWidth: 66),
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF493016), Color(0xFF24160D)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Color(0x66D5AA5A)),
            ),
            child: Column(
              children: [
                Coin(size: coinS),
                SizedBox(height: 2),
                Text(faNum(_me.coins),
                    style: TextStyle(
                        fontSize: coinsF,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFF3D48F))),
                Opacity(
                  opacity: 0.65,
                  child: Text(s('coins'),
                      style: TextStyle(
                          fontSize: coinsLabF,
                          letterSpacing: 1.0,
                          color: Color(0xFFF3D48F))),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _rarityColor(String r) => switch (r) {
        'rare' => Color(0xFFA9D8F6),
        'epic' => Color(0xFFD8B5FF),
        'legendary' => Color(0xFFF5D17C),
        _ => Color(0xFFE9DFCA),
      };

  Widget _itemCard(ShopItem item) {
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final rarF = (sheetW * 0.021).clamp(7.5, 8.0);
    final badgeS = (sheetW * 0.051).clamp(16.0, 20.0);
    final nameF = (sheetW * 0.044).clamp(14.0, 17.0);
    final subF = (sheetW * 0.031).clamp(10.5, 12.0);
    final equipped = _equipped.contains(item.id);
    return PopIn(
      child: GestureDetector(
        onTap: () {
          GameAudio.click();
          setState(() => _sel = item);
          _showPreview(item);
        },
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xF5492D1B), Color(0xFA190F0A)],
              stops: [0, 1],
            ),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: equipped
                  ? Color(0xFFE8C767)
                  : Color(0x40DFB96F),
              width: equipped ? 1.5 : 1,
            ),
            boxShadow: equipped
                ? [
                    BoxShadow(
                        color: Color(0x55E8C767), blurRadius: 0, spreadRadius: 1),
                    BoxShadow(
                        color: Color(0x70000000),
                        blurRadius: 10,
                        offset: Offset(0, 8)),
                  ]
                : [
                    BoxShadow(
                        color: Color(0x50000000),
                        blurRadius: 9,
                        offset: Offset(0, 7)),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(17),
            child: Column(
              children: [
                Container(
                  height: _stageHeightFor(item.type),
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.1),
                      radius: 1.1,
                      colors: [
                        Color(0x30C09048),
                        Color(0x00000000),
                      ],
                      stops: [0, 0.65],
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Padding(
                          padding: EdgeInsets.all(6),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                  color:
                                      Color(0x21E6C27F)),
                            ),
                          ),
                        ),
                      ),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          // Cap the nominal preview size so the *visual*
                          // bounds stay inside the stage border on
                          // narrow screens: rotated card pair spans
                          // ~1.116x its nominal width, a frame's outer
                          // diameter up to ~1.71x the portrait size.
                          final avail = constraints.maxWidth - 16;
                          double size;
                          if (item.type == 'cardback') {
                            final byWidth = avail / 1.116;
                            size = byWidth < 132 ? byWidth : 132;
                          } else if (item.type == 'frame') {
                            final byWidth = avail / 1.71;
                            size = byWidth < 84 ? byWidth : 84;
                          } else {
                            size = 84;
                          }
                          return Center(
                              child: ItemPreview(item: item, size: size));
                        },
                      ),
                      PositionedDirectional(
                        top: 9,
                        start: 9,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Color(0xC9100C09),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: _rarityColor(item.rarity)
                                    .withAlpha(128)),
                          ),
                          child: Text(_rarityFa[item.rarity] ?? item.rarity,
                              style: TextStyle(
                                  fontSize: rarF,
                                  fontWeight: FontWeight.w900,
                                  color: _rarityColor(item.rarity))),
                        ),
                      ),
                      if (equipped)
                        PositionedDirectional(
                          top: 8,
                          end: 9,
                          child: Container(
                            width: badgeS,
                            height: badgeS,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Color(0xFF286C46),
                              shape: BoxShape.circle,
                            ),
                            child: Text('✓',
                                style: TextStyle(
                                    fontSize: badgeS * 0.6, color: Colors.white)),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.center,
                          child: Text(item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: nameF,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFF5EAD5))),
                        ),
                        if (item.sub != null) ...[
                          SizedBox(height: 3),
                          Align(
                            alignment: Alignment.center,
                            child: Text(item.sub!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: subF,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0x99E8C767))),
                          ),
                        ],
                        SizedBox(height: 12),
                        _bottomButton(item, equipped),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomButton(ShopItem item, bool equipped) {
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final btn14 = (sheetW * 0.036).clamp(12.0, 14.0);
    final btn15 = (sheetW * 0.038).clamp(12.5, 15.0);
    final btn13 = (sheetW * 0.033).clamp(11.0, 13.0);
    final owned = _owned.contains(item.id) || equipped;
    if (owned) {
      if (equipped) {
        return GameButton.ghost(
          expand: true,
          minHeight: 0,
          padding: EdgeInsets.symmetric(vertical: 9),
          fontSize: btn14,
          onPressed: null,
          child: Text(s('equipped')),
        );
      }
      return GameButton.gold(
        expand: true,
        minHeight: 0,
        padding: EdgeInsets.symmetric(vertical: 9),
        fontSize: btn15,
        onPressed: () => _act('equip', item),
        child: Text(s('equip')),
      );
    }
    if (item.price != null && item.bundleId == null) {
      return GameButton.gold(
        expand: true,
        minHeight: 0,
        padding: EdgeInsets.symmetric(vertical: 9),
        fontSize: btn15,
        onPressed: _me.coins >= item.price! ? () => _act('buy', item) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s('buy_prefix')),
            Text(faNum(item.price!)),
            SizedBox(width: 4),
            Coin(size: btn15 + 1),
          ],
        ),
      );
    }
    return GameButton.ghost(
      expand: true,
      minHeight: 0,
      padding: EdgeInsets.symmetric(vertical: 9),
      fontSize: btn13,
      onPressed: null,
      child: Text(item.bundleId != null ? s('exclusive') : s('reward_only')),
    );
  }

  Widget _packCard(CoinPack p, int i) {
    const icons = ['🪙', '💰', '💰', '🏺', '🏦', '👑'];
    // Sizes derive from the tile width (2-col estimate; clamps keep
    // wide-window tiles at design size) so packs shrink smoothly
    // in narrow windows instead of overflowing their tile.
    final cellW = (MediaQuery.sizeOf(context).width - 64) / 2;
    final iconFs = (cellW * 0.30).clamp(28.0, 46.0);
    final coinFs = (cellW * 0.13).clamp(14.0, 20.0);
    final oldF = (cellW * 0.075).clamp(9.5, 11.0);
    final btnF = (cellW * 0.10).clamp(12.0, 14.0);
    final badgeF = (cellW * 0.07).clamp(9.0, 10.0);
    return PopIn(
      child: Container(
        padding: EdgeInsets.all((cellW * 0.06).clamp(10.0, 16.0)),
        decoration: panelDecoration(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(icons[i % icons.length],
                    style: TextStyle(fontSize: iconFs)),
                SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(faNum(p.coins),
                        style: TextStyle(
                            fontSize: coinFs,
                            fontWeight: FontWeight.w900,
                            color: GameColors.gold)),
                    SizedBox(width: 4),
                    Coin(size: coinFs * 0.9),
                  ],
                ),
                if (p.discount > 0)
                  Text(sf('toman_n', [faNum(p.undiscounted)]),
                      style: TextStyle(
                          fontSize: oldF,
                          color: Color(0x66FFFFFF),
                          decoration: TextDecoration.lineThrough)),
                SizedBox(height: 4),
                GameButton.gold(
                  expand: true,
                  padding: EdgeInsets.symmetric(vertical: 8),
                  minHeight: 0,
                  fontSize: btnF,
                  onPressed: () => _purchase(p.id),
                  child: Text(sf('toman_n', [faNum(p.price)])),
                ),
              ],
            ),
            if (p.discount > 0)
              PositionedDirectional(
                top: -8,
                end: -8,
                child: Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Color(0xFFE5484D),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(sf('discount_off', [faNum((p.discount * 100).round())]),
                      style: TextStyle(
                          fontSize: badgeF,
                          fontWeight: FontWeight.w900,
                          color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // One bundle item at a shared visual size. The frame preview
  // draws the bundle's OWN avatar inside its frame at 0.46x (the
  // frame artwork overflows its portrait box ~2.4x, so 0.46x
  // lands at the same visual size as its neighbours).
  Widget _bundlePreview(ShopItem bundleAvatar, ShopItem it, double size) {
    if (it.type == 'frame') {
      return AvatarWidget(
          avatar: bundleAvatar.id, frame: it.id, size: size * 0.46);
    }
    if (it.type == 'cardback') {
      return ItemPreview(item: it, size: size * 0.95);
    }
    return ItemPreview(item: it, size: size * 0.9);
  }

  ShopItem _bundleAvatarOf(ShopItem b) {
    return b.bundleItems
        .map((id) => shopItemById[id])
        .whereType<ShopItem>()
        .firstWhere((it) => it.type == 'avatar',
            orElse: () => shopItemById['av_fox']!);
  }

  List<ShopItem> _bundleItemsOf(ShopItem b) {
    return b.bundleItems
        .map((id) => shopItemById[id])
        .whereType<ShopItem>()
        .toList();
  }

  Widget _bundleCard(ShopItem b) {
    // Special-bundles showcase (Clash-Royale-style market tile,
    // device feedback Dec 28): the card is ONE epic full-bleed
    // artwork with a soft auto-slideshow of the bundle's items
    // floating on it (padded panel at the right edge, like the
    // reference). No button, no preview row under it — tapping
    // the tile opens the invoice-style contents popup.
    final items = _bundleItemsOf(b);
    if (items.isEmpty) return const SizedBox.shrink();
    return PopIn(
      child: _BundleBanner(
        bundle: b,
        items: items,
        bundleAvatar: _bundleAvatarOf(b),
        owned: _owned.contains(b.id),
        onTap: () => _showBundlePopup(b),
      ),
    );
  }

  // Invoice-style contents popup: every item as a row (1:1
  // preview, bold name, one boastful line), grand total at the
  // bottom like a receipt, buy button under the total.
  Future<void> _showBundlePopup(ShopItem b) async {
    var alive = true;
    final items = _bundleItemsOf(b);
    final bundleAvatar = _bundleAvatarOf(b);
    await showGameModal<void>(
      context,
      title: b.name,
      child: StatefulBuilder(
        builder: (ctx, setDlg) {
          final dlgW = MediaQuery.sizeOf(ctx).width;
          final nameF = (dlgW * 0.042).clamp(14.5, 17.0);
          final descF = (dlgW * 0.034).clamp(11.0, 13.0);
          final totF = (dlgW * 0.046).clamp(15.0, 18.0);
          final btnF = (dlgW * 0.04).clamp(13.5, 16.0);
          final prevBox = (dlgW * 0.152).clamp(54.0, 64.0);
          final owned = _owned.contains(b.id);
          String descOf(ShopItem it) {
            final d = _bundleDesc[it.id];
            if (d != null) return AppLang.isFa ? d.$1 : d.$2;
            return it.sub ?? '';
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                PopIn(
                  delay: Duration(milliseconds: 70 * i),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: prevBox,
                        height: prevBox,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0x14E8C767),
                          border: Border.all(
                              color: const Color(0x38E8C767), width: 1),
                        ),
                        child: Center(
                            child: _bundlePreview(
                                bundleAvatar, items[i], prevBox * 0.92)),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(items[i].name,
                                style: TextStyle(
                                    fontSize: nameF,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFFF5EAD5))),
                            SizedBox(height: 3),
                            Text(descOf(items[i]),
                                style: TextStyle(
                                    fontSize: descF,
                                    height: 1.35,
                                    color: const Color(0xB3FFFFFF))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (i < items.length - 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 11),
                    child: Divider(height: 1, color: Color(0x1AE8C767)),
                  ),
              ],
              SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0x14E8C767),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x38E8C767)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(s('bundle_total'),
                        style: TextStyle(
                            fontSize: totF,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xD9F5EAD5))),
                    Text(sf('toman_n', [faNum(b.premiumPrice ?? 0)]),
                        style: TextStyle(
                            fontSize: totF,
                            fontWeight: FontWeight.w900,
                            color: GameColors.gold)),
                  ],
                ),
              ),
              SizedBox(height: 14),
              if (owned)
                GameButton.ghost(
                  expand: true,
                  fontSize: btnF,
                  minHeight: 0,
                  onPressed: null,
                  child: Text(s('owned')),
                )
              else
                GameButton.gold(
                  expand: true,
                  fontSize: btnF,
                  onPressed: () async {
                    await _purchase(b.id);
                    if (alive) setDlg(() {});
                  },
                  child: Text(
                      "${s('bundle_buy')} • ${sf('toman_n', [faNum(b.premiumPrice ?? 0)])}"),
                ),
            ],
          );
        },
      ),
    );
    alive = false;
  }

  Future<void> _showPreview(ShopItem item) async {
    var dlgAlive = true;
    await showGameModal<void>(
      context,
      title: item.name,
      child: StatefulBuilder(
        builder: (ctx, setDlg) {
          // Live reads: after buy/equip/unequip the button flips
          // Buy -> Equip -> Unequip in place (no stale already_owned).
          // Continuous sizes tied to the dialog width (390px baseline).
          final dlgW = MediaQuery.sizeOf(ctx).width;
          final prevLabF = (dlgW * 0.031).clamp(10.5, 12.0);
          final prevS = (dlgW * 0.28).clamp(84.0, 110.0);
          final prevCardS = (dlgW * 0.31).clamp(92.0, 120.0);
          final subF = (dlgW * 0.033).clamp(11.0, 13.0);
          final endF = (dlgW * 0.036).clamp(12.0, 14.0);
          final equipped = _equipped.contains(item.id);
          final owned = _owned.contains(item.id) || equipped;
          void act(String action) => _act(action, item, onDone: () {
                if (dlgAlive) setDlg(() {});
              });
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                children: [
                  Text(s('preview'),
                      style: TextStyle(
                          fontSize: prevLabF,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.6,
                          color: Color(0x66FFFFFF))),
                  SizedBox(height: 24),
                  if (item.type == 'avatar')
                    AvatarWidget(avatar: item.id, frame: _me.frame, size: prevS)
                  else if (item.type == 'frame')
                    AvatarWidget(avatar: _me.avatar, frame: item.id, size: prevS)
                  else if (item.type == 'cardback')
                    ItemPreview(item: item, size: prevCardS)
                  else
                    ItemPreview(item: item, size: prevS),
                ],
              ),
              SizedBox(height: 28),
              if (item.sub != null) ...[
                Text(item.sub!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: subF, color: Color(0x99E8C767))),
                SizedBox(height: 14),
              ],
              if (owned)
                if (equipped)
                  GameButton.ghost(
                    expand: true,
                    onPressed: () => act('unequip'),
                    child: Text(s('unequip')),
                  )
                else
                  GameButton.gold(
                    expand: true,
                    onPressed: () => act('equip'),
                    child: Text(s('equip')),
                  )
              else if (item.price != null && item.bundleId == null)
                GameButton.gold(
                  expand: true,
                  onPressed:
                      _me.coins >= item.price! ? () => act('buy') : null,
                  child: _me.coins < item.price!
                      ? Text(s('err_insufficient_coins'))
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(s('buy_prefix')),
                            Text(faNum(item.price!)),
                            SizedBox(width: 4),
                            Coin(size: endF + 2),
                          ],
                        ),
                )
              else
                Text(item.bundleId != null ? s('exclusive') : s('reward_only'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: endF, color: Color(0x99FFFFFF))),
            ],
          );
        },
      ),
    );
    dlgAlive = false;
    if (mounted) setState(() => _sel = null);
  }
}


/// Special-bundle market tile: full-bleed epic artwork with the
/// bundle's items auto-sliding in a floating panel on the right
/// edge (Clash-Royale "Legendary Market" reference, Dec 28).
/// The whole tile is the tap target — the contents/invoice
/// popup handles price and purchase.
class _BundleBanner extends StatefulWidget {
  final ShopItem bundle;
  final List<ShopItem> items;
  final ShopItem bundleAvatar;
  final bool owned;
  final VoidCallback onTap;

  const _BundleBanner({
    super.key,
    required this.bundle,
    required this.items,
    required this.bundleAvatar,
    required this.owned,
    required this.onTap,
  });

  @override
  State<_BundleBanner> createState() => _BundleBannerState();
}

class _BundleBannerState extends State<_BundleBanner> {
  int _idx = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.items.length > 1) {
      _timer = Timer.periodic(const Duration(milliseconds: 2600), (_) {
        if (mounted) {
          setState(() => _idx = (_idx + 1) % widget.items.length);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _preview(ShopItem it, double size) {
    if (it.type == 'frame') {
      return AvatarWidget(
          avatar: widget.bundleAvatar.id, frame: it.id, size: size * 0.46);
    }
    if (it.type == 'cardback') {
      return ItemPreview(item: it, size: size * 0.95);
    }
    return ItemPreview(item: it, size: size * 0.9);
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final b = widget.bundle;
    final art = b.id == 'bundle_pari'
        ? 'assets/art/bundle_pari.jpg'
        : 'assets/art/bundle_shah.jpg';
    final it = widget.items[_idx % widget.items.length];
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x59E8C767), width: 1.4),
          boxShadow: const [
            BoxShadow(
                color: Color(0x33000000),
                blurRadius: 18,
                offset: Offset(0, 8)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              // Tall tile (0.62 of width, like the CR reference):
              // a skinny banner starved the slideshow panel.
              final h = (w * 0.62).clamp(150.0, 300.0);
              final pad = (w * 0.036).clamp(10.0, 16.0);
              final panelW = (w * 0.345).clamp(104.0, 176.0);
              final nameF = (w * 0.056).clamp(18.0, 26.0);
              final subF = (w * 0.033).clamp(10.5, 13.0);
              final chipF = (w * 0.029).clamp(9.5, 11.5);
              final hintF = (w * 0.027).clamp(8.5, 10.5);
              final dotS = (w * 0.016).clamp(5.0, 7.0);
              const shadow = [
                Shadow(
                    color: Color(0xB3000000),
                    blurRadius: 8,
                    offset: Offset(0, 2)),
              ];
              return SizedBox(
                height: h,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Image.asset(art,
                          fit: BoxFit.cover,
                          alignment: const Alignment(-0.45, 0),
                          errorBuilder: (_, __, ___) => const SizedBox.expand(
                              child: ColoredBox(
                                  color: Color(0xFF2A1A08)))),
                    ),
                    // Bottom scrim for the title block.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: h * 0.62,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Color(0x99000000)],
                          ),
                        ),
                      ),
                    ),
                    // Title block (physical left: the artwork's
                    // hero lives on the left, the slideshow panel
                    // owns the right edge like the CR reference).
                    Positioned(
                      left: pad,
                      bottom: pad,
                      width: w * 0.56,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFF3D27A),
                                      Color(0xFFC99B3F)
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(s('rarity_legendary'),
                                    style: TextStyle(
                                        fontSize: chipF,
                                        fontWeight: FontWeight.w900,
                                        color: const Color(0xFF3A2503))),
                              ),
                              if (widget.owned) ...[
                                SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0x66000000),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                        color: const Color(0xAAE8C767)),
                                  ),
                                  child: Text(s('owned'),
                                      style: TextStyle(
                                          fontSize: chipF,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFFF5EAD5))),
                                ),
                              ],
                            ],
                          ),
                          SizedBox(height: 6),
                          Text(b.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: nameF,
                                  fontWeight: FontWeight.w900,
                                  shadows: shadow,
                                  color: const Color(0xFFFFE9B8))),
                          SizedBox(height: 2),
                          Text(s('bundle_set'),
                              style: TextStyle(
                                  fontSize: subF,
                                  fontWeight: FontWeight.w600,
                                  shadows: shadow,
                                  color: const Color(0xE6FFFFFF))),
                        ],
                      ),
                    ),
                    // Slideshow panel floating on the artwork,
                    // padded in from the right/top/bottom edges.
                    Positioned(
                      top: pad,
                      bottom: pad,
                      right: pad,
                      width: panelW,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xB3120B06), Color(0xD9120B06)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: const Color(0x73E8C767), width: 1.2),
                          boxShadow: const [
                            BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 14,
                                offset: Offset(0, 5)),
                          ],
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, pc) {
                                  var s2 = pc.maxWidth * 0.84;
                                  if (s2 > pc.maxHeight * 0.96) {
                                    s2 = pc.maxHeight * 0.96;
                                  }
                                  return Center(
                                    child: AnimatedSwitcher(
                                      duration:
                                          const Duration(milliseconds: 520),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, anim) {
                                        final slide = Tween<Offset>(
                                          begin: const Offset(0.22, 0),
                                          end: Offset.zero,
                                        ).animate(anim);
                                        return FadeTransition(
                                          opacity: anim,
                                          child: SlideTransition(
                                              position: slide,
                                              child: ScaleTransition(
                                                  scale: Tween<double>(
                                                          begin: 0.92, end: 1.0)
                                                      .animate(anim),
                                                  child: child)),
                                        );
                                      },
                                      child: KeyedSubtree(
                                        key: ValueKey(it.id),
                                        child: _preview(it, s2),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var i = 0;
                                    i < widget.items.length;
                                    i++)
                                  AnimatedContainer(
                                    duration:
                                        const Duration(milliseconds: 300),
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 2.5),
                                    width: i == _idx ? dotS * 2.6 : dotS,
                                    height: dotS,
                                    decoration: BoxDecoration(
                                      color: i == _idx
                                          ? GameColors.gold
                                          : const Color(0x59FFFFFF),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(s('bundle_tap_info'),
                                style: TextStyle(
                                    fontSize: hintF,
                                    color: const Color(0xB3FFFFFF))),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
