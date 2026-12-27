import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/game_cards.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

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
    _load();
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

  Future<void> _purchase(String productId) async {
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
                  height: 36,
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
                                    fontSize: 14,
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
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.44,
                              color: Color(0xFFE7C982))),
                      Text(sf('items_n', [faNum(_items.length)]),
                          style: TextStyle(
                              fontSize: 10,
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
                Text(s('paymentsOff'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0x80FFFFFF))),
              ],
              if (_tab == 'bundles') ...[
                SizedBox(height: 12),
                for (final b in catalog.where((i) => i.type == 'bundle')) ...[
                  RepaintBoundary(child: _bundleCard(b)),
                  SizedBox(height: 12),
                ],
                Text(s('paymentsOff'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0x80FFFFFF))),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading() {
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
                Text('HOKM SARAA · BAZAAR',
                    style: TextStyle(
                        fontSize: 9,
                        letterSpacing: 1.8,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFD6AD61))),
                SizedBox(height: 3),
                Text(s('store_title'),
                    style: TextStyle(
                        fontSize: 22,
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
                      style: TextStyle(fontSize: 11, color: Color(0xFFE8D9BD))),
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
                Coin(size: 19),
                SizedBox(height: 2),
                Text(faNum(_me.coins),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFF3D48F))),
                Opacity(
                  opacity: 0.65,
                  child: Text(s('coins'),
                      style: TextStyle(
                          fontSize: 8,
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
                                  fontSize: 8,
                                  fontWeight: FontWeight.w900,
                                  color: _rarityColor(item.rarity))),
                        ),
                      ),
                      if (equipped)
                        PositionedDirectional(
                          top: 8,
                          end: 9,
                          child: Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Color(0xFF286C46),
                              shape: BoxShape.circle,
                            ),
                            child: Text('✓',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.white)),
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
                                  fontSize: 17,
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
                                    fontSize: 12,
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
    final owned = _owned.contains(item.id);
    if (owned) {
      if (equipped) {
        return GameButton.ghost(
          expand: true,
          minHeight: 0,
          padding: EdgeInsets.symmetric(vertical: 9),
          fontSize: 14,
          onPressed: null,
          child: Text(s('equipped')),
        );
      }
      return GameButton.gold(
        expand: true,
        minHeight: 0,
        padding: EdgeInsets.symmetric(vertical: 9),
        fontSize: 15,
        onPressed: () => _act('equip', item),
        child: Text(s('equip')),
      );
    }
    if (item.price != null && item.bundleId == null) {
      return GameButton.gold(
        expand: true,
        minHeight: 0,
        padding: EdgeInsets.symmetric(vertical: 9),
        fontSize: 15,
        onPressed: _me.coins >= item.price! ? () => _act('buy', item) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s('buy_prefix')),
            Text(faNum(item.price!)),
            SizedBox(width: 4),
            Coin(size: 16),
          ],
        ),
      );
    }
    return GameButton.ghost(
      expand: true,
      minHeight: 0,
      padding: EdgeInsets.symmetric(vertical: 9),
      fontSize: 13,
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
                          fontSize: 11,
                          color: Color(0x66FFFFFF),
                          decoration: TextDecoration.lineThrough)),
                SizedBox(height: 4),
                GameButton.gold(
                  expand: true,
                  padding: EdgeInsets.symmetric(vertical: 8),
                  minHeight: 0,
                  fontSize: 14,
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
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bundleCard(ShopItem b) {
    return PopIn(
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: panelDecoration(),
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(b.name,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: GameColors.gold)),
            ),
            SizedBox(height: 12),
            // Previews shrink-to-fit on narrow windows instead of
            // overflowing the card (4 × 64dp exceeds min widths).
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final id in b.bundleItems)
                    if (shopItemById[id] != null)
                      ItemPreview(item: shopItemById[id]!, size: 64),
                ],
              ),
            ),
            SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s('exclusive'),
                    style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF))),
                GameButton.gold(
                  padding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  minHeight: 0,
                  fontSize: 14,
                  onPressed: () => _purchase(b.id),
                  child: Text(sf('toman_n', [faNum(b.premiumPrice ?? 0)])),
                ),
              ],
            ),
          ],
        ),
      ),
    );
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
          final equipped = _equipped.contains(item.id);
          final owned = _owned.contains(item.id);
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
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.6,
                          color: Color(0x66FFFFFF))),
                  SizedBox(height: 24),
                  if (item.type == 'avatar')
                    AvatarWidget(avatar: item.id, frame: _me.frame, size: 110)
                  else if (item.type == 'frame')
                    AvatarWidget(avatar: _me.avatar, frame: item.id, size: 110)
                  else if (item.type == 'cardback')
                    ItemPreview(item: item, size: 120)
                  else
                    ItemPreview(item: item, size: 110),
                ],
              ),
              SizedBox(height: 28),
              if (item.sub != null) ...[
                Text(item.sub!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, color: Color(0x99E8C767))),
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
                            Coin(size: 16),
                          ],
                        ),
                )
              else
                Text(item.bundleId != null ? s('exclusive') : s('reward_only'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 14, color: Color(0x99FFFFFF))),
            ],
          );
        },
      ),
    );
    dlgAlive = false;
    if (mounted) setState(() => _sel = null);
  }
}
