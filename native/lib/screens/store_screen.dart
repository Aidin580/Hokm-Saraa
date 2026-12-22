import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/screen_scaffold.dart';

/// Store (web Store.tsx): item tabs by type, coin packs, bundles,
/// preview dialog with buy/equip/unequip.
class StoreScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final ValueChanged<Me> onMeChanged;

  const StoreScreen({
    super.key,
    required this.api,
    required this.me,
    required this.onMeChanged,
  });

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

const _typeLabels = <String, String>{
  'avatar': 'آواتارها',
  'frame': 'قاب‌ها',
  'cardback': 'پشت کارت',
  'badge': 'نشان‌ها',
  'table': 'میزها',
};

class _StoreScreenState extends State<StoreScreen> {
  Set<String> _owned = {};
  bool _loading = true;
  bool _busy = false;
  int _tab = 0; // 0 items | 1 packs | 2 bundles
  String _type = 'avatar';

  Set<String> get _equipped => {
        widget.me.avatar,
        widget.me.frame,
        widget.me.cardBack,
        widget.me.tableSkin,
        ...widget.me.badges,
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.storeState();
      if (!mounted) return;
      setState(() {
        _owned = {
          for (final e in (r['owned'] as List? ?? [])) '$e',
        };
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showGameToast(context, e is ApiException ? errorFa(e.code) : 'خطا');
    }
  }

  Future<void> _refreshMe() async {
    try {
      final r = await widget.api.fetchMe();
      widget.onMeChanged(r.me);
    } catch (_) {}
  }

  Future<void> _act(String action, ShopItem item, BuildContext dialogCtx) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.storeAction(action, item.id);
      if (!mounted) return;
      Navigator.of(dialogCtx).pop();
      if (action == 'buy') {
        GameAudio.coin();
        showGameToast(context, 'به مجموعه اضافه شد');
      } else {
        GameAudio.click();
      }
      await _load();
      await _refreshMe();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _purchase(String productId) async {
    try {
      await widget.api
          .postJson('/api/store', {'action': 'purchase', 'productId': productId});
      if (!mounted) return;
      showGameToast(context, 'خرید انجام شد');
      await _refreshMe();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    }
  }

  void _openItem(ShopItem item) {
    GameAudio.click();
    final owned = _owned.contains(item.id);
    final equipped = _equipped.contains(item.id);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GameColors.panel,
        title: Text(item.fa,
            style: const TextStyle(color: GameColors.gold, fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('پیش‌نمایش',
                style: TextStyle(fontSize: 11, color: Colors.white38)),
            const SizedBox(height: 10),
            if (item.type == 'avatar')
              AvatarWidget(avatar: item.id, frame: widget.me.frame, size: 110)
            else if (item.type == 'frame')
              AvatarWidget(avatar: widget.me.avatar, frame: item.id, size: 110)
            else
              ItemPreview(item: item, size: 120),
            const SizedBox(height: 10),
            Text(rarityFa(item.rarity),
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('بستن')),
          if (owned)
            FilledButton(
              onPressed: _busy ? null : () => _act(equipped ? 'unequip' : 'equip', item, ctx),
              style: FilledButton.styleFrom(
                  backgroundColor: GameColors.gold,
                  foregroundColor: const Color(0xFF2A1D00)),
              child: Text(equipped ? 'برداشتن' : 'پوشیدن'),
            )
          else if (item.price != null && item.bundleId == null)
            FilledButton(
              onPressed: _busy || widget.me.coins < item.price!
                  ? null
                  : () => _act('buy', item, ctx),
              style: FilledButton.styleFrom(
                  backgroundColor: GameColors.gold,
                  foregroundColor: const Color(0xFF2A1D00)),
              child: Text(widget.me.coins < item.price!
                  ? 'سکه کافی نیست'
                  : 'خرید · ${faNum(item.price!)} 🪙'),
            )
          else
            const Text('فقط با جایزه / باندل',
                style: TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GameScreenScaffold(
      title: 'فروشگاه',
      right: CoinsChip(coins: widget.me.coins),
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('HOKM SARAA · BAZAAR',
              style: TextStyle(fontSize: 10, color: Colors.white38)),
          const Text('گنجینه‌ی حکم‌سرا',
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: GameColors.gold)),
          const SizedBox(height: 4),
          const Text('ظاهر دلخواهت را برای دورهمی بعدی انتخاب کن.',
              style: TextStyle(fontSize: 12, color: Colors.white54)),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(end: i < 2 ? 8 : 0),
                    child: ChoiceChip(
                      label: Text(['آیتم‌ها', 'بسته سکه', 'باندل‌ها'][i]),
                      selected: _tab == i,
                      onSelected: (_) {
                        GameAudio.click();
                        setState(() => _tab = i);
                      },
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (_loading)
            const Center(
                child: CircularProgressIndicator(color: GameColors.gold))
          else if (_tab == 0)
            _itemsTab()
          else if (_tab == 1)
            _packsTab()
          else
            _bundlesTab(),
        ],
      ),
    );
  }

  Widget _itemsTab() {
    final items = catalog.where((i) => i.type == _type).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final e in _typeLabels.entries)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(e.value),
                    selected: _type == e.key,
                    onSelected: (_) {
                      GameAudio.click();
                      setState(() => _type = e.key);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('مجموعه‌ی انتخاب‌شده',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white54)),
            Text('${faNum(items.length)} آیتم',
                style: const TextStyle(fontSize: 11, color: Colors.white38)),
          ],
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.8,
          ),
          itemBuilder: (_, idx) {
            final item = items[idx];
            final owned = _owned.contains(item.id);
            final equipped = _equipped.contains(item.id);
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _openItem(item),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: GameColors.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: equipped ? GameColors.gold : GameColors.line,
                      width: equipped ? 2 : 1),
                ),
                child: Column(
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0x40000000),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(rarityFa(item.rarity),
                            style: const TextStyle(
                                fontSize: 9, color: GameColors.gold)),
                      ),
                    ),
                    Expanded(child: Center(child: ItemPreview(item: item, size: 72))),
                    Text(item.fa,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                      owned
                          ? (equipped ? '✓ پوشیده شده' : 'در مجموعه دارید')
                          : item.bundleId != null
                              ? 'انحصاری باندل'
                              : item.price == null
                                  ? 'فقط جایزه'
                                  : '${faNum(item.price!)} 🪙',
                      style: TextStyle(
                          fontSize: 11,
                          color: owned
                              ? const Color(0xFF7BE0A8)
                              : GameColors.gold),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _packsTab() {
    const emojis = ['🪙', '💰', '💰', '🏺', '🏦', '👑'];
    return Column(
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: coinPacks.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.95,
          ),
          itemBuilder: (_, i) {
            final p = coinPacks[i];
            return Stack(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: panelDecoration(),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(emojis[i], style: const TextStyle(fontSize: 34)),
                      const SizedBox(height: 4),
                      Text('${faNum(p.coins)} 🪙',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: GameColors.gold)),
                      if (p.discount > 0)
                        Text('${faNum(p.undiscounted)} تومان',
                            style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white38,
                                decoration: TextDecoration.lineThrough)),
                      const SizedBox(height: 6),
                      FilledButton(
                        onPressed: () => _purchase(p.id),
                        style: FilledButton.styleFrom(
                            backgroundColor: GameColors.gold,
                            foregroundColor: const Color(0xFF2A1D00)),
                        child: Text('${faNum(p.price)} تومان'),
                      ),
                    ],
                  ),
                ),
                if (p.discount > 0)
                  PositionedDirectional(
                    top: 8,
                    end: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5484D),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text('${faNum((p.discount * 100).round())}٪ تخفیف',
                          style: const TextStyle(
                              fontSize: 9, fontWeight: FontWeight.bold)),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        const Text('پرداخت آنلاین به‌زودی فعال می‌شود.',
            style: TextStyle(fontSize: 12, color: Colors.white54)),
      ],
    );
  }

  Widget _bundlesTab() {
    final bundles = catalog.where((i) => i.type == 'bundle').toList();
    return Column(
      children: [
        for (final b in bundles)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: panelDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(b.fa,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: GameColors.gold)),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final id in b.bundleItems)
                      if (shopItemById[id] != null)
                        ItemPreview(item: shopItemById[id]!, size: 46),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('انحصاری',
                        style:
                            TextStyle(fontSize: 12, color: Colors.white54)),
                    FilledButton(
                      onPressed: () => _purchase(b.id),
                      style: FilledButton.styleFrom(
                          backgroundColor: GameColors.gold,
                          foregroundColor: const Color(0xFF2A1D00)),
                      child: Text('${faNum(b.premiumPrice ?? 0)} تومان'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const Text('پرداخت آنلاین به‌زودی فعال می‌شود.',
            style: TextStyle(fontSize: 12, color: Colors.white54)),
      ],
    );
  }
}
