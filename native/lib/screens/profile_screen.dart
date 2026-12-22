import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/screen_scaffold.dart';

class _PublicProfile {
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final int level;
  final int wins;
  final int matches;
  final double winPct;
  final List<String> badges;

  const _PublicProfile({
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    required this.level,
    required this.wins,
    required this.matches,
    required this.winPct,
    required this.badges,
  });

  factory _PublicProfile.fromJson(Map<String, dynamic> j) => _PublicProfile(
        publicId: (j['publicId'] as num?)?.toInt() ?? 0,
        username: '${j['username'] ?? ''}',
        avatar: '${j['avatar'] ?? 'av_cyrus'}',
        frame: '${j['frame'] ?? 'fr_basic'}',
        level: (j['level'] as num?)?.toInt() ?? 1,
        wins: (j['wins'] as num?)?.toInt() ?? 0,
        matches: (j['matches'] as num?)?.toInt() ?? 0,
        winPct: (j['winPct'] as num?)?.toDouble() ?? 0,
        badges: j['badges'] is List
            ? List<String>.from((j['badges'] as List).map((e) => '$e'))
            : const [],
      );
}

/// Public profile (web ProfileModal) + match history for self +
/// report dialog + entry to the inventory/loadout screen.
class ProfileScreen extends StatefulWidget {
  final ApiClient api;
  final int publicId;
  final ValueChanged<Me>? onMeChanged;

  const ProfileScreen({
    super.key,
    required this.api,
    required this.publicId,
    this.onMeChanged,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  _PublicProfile? _profile;
  String _relation = 'none';
  Me? _myMe;
  List<dynamic> _history = [];
  int _bestStreak = 0;
  int _netCoins = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.profileOf(widget.publicId);
      final prof =
          _PublicProfile.fromJson(Map<String, dynamic>.from(r['profile'] as Map));
      if (!mounted) return;
      setState(() {
        _profile = prof;
        _relation = '${r['relation'] ?? 'none'}';
        _loading = false;
      });
      if (_relation == 'self') {
        await _loadSelfExtras();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorFa(e.code);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorFa('network');
      });
    }
  }

  Future<void> _loadSelfExtras() async {
    try {
      final meRes = await widget.api.fetchMe();
      if (mounted) {
        setState(() => _myMe = meRes.me);
        widget.onMeChanged?.call(meRes.me);
      }
    } catch (_) {}
    try {
      final h = await widget.api.history();
      if (!mounted) return;
      setState(() {
        _history = (h['items'] as List?) ?? [];
        _bestStreak = (h['bestStreak'] as num?)?.toInt() ?? 0;
        _netCoins = (h['netCoins'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {}
  }

  Future<void> _friendAct(String action) async {
    try {
      await widget.api.friendAction(action, widget.publicId);
      GameAudio.click();
      if (!mounted) return;
      showGameToast(context, 'انجام شد');
      await _load();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    }
  }

  void _copyId() {
    Clipboard.setData(ClipboardData(text: '${widget.publicId}'));
    showGameToast(context, 'کپی شد');
    GameAudio.click();
  }

  Future<void> _openReport() async {
    const cats = <(String, String)>[
      ('cheating', 'تقلب'),
      ('malicious', 'رفتار بد'),
      ('username', 'نام کاربری نامناسب'),
      ('bug_exploit', 'بهره‌برداری از باگ'),
      ('other', 'سایر'),
    ];
    var cat = 'cheating';
    final noteCtrl = TextEditingController();
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: GameColors.panel,
          title: const Text('گزارش کاربر',
              style: TextStyle(color: GameColors.gold, fontSize: 17)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in cats)
                RadioListTile<String>(
                  value: c.$1,
                  groupValue: cat,
                  title: Text(c.$2, style: const TextStyle(fontSize: 14)),
                  onChanged: (v) => setLocal(() => cat = v ?? 'cheating'),
                ),
              TextField(
                  enableSuggestions: false,
                  autocorrect: false,
                controller: noteCtrl,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'توضیح (اختیاری)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                  backgroundColor: GameColors.gold,
                  foregroundColor: const Color(0xFF2A1D00)),
              child: const Text('ارسال گزارش'),
            ),
          ],
        ),
      ),
    );
    if (sent != true || !mounted) return;
    try {
      await widget.api
          .reportUser(widget.publicId, cat, noteCtrl.text.trim());
      if (!mounted) return;
      showGameToast(context, 'گزارش ارسال شد');
    } on ApiException catch (e) {
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    }
  }

  void _openInventory() {
    final me = _myMe;
    if (me == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => InventoryScreen(
        api: widget.api,
        me: me,
        onMeChanged: (updated) {
          setState(() => _myMe = updated);
          widget.onMeChanged?.call(updated);
          _load();
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    return GameScreenScaffold(
      title: 'پروفایل',
      scrollable: true,
      child: _loading
          ? const Center(
              child: CircularProgressIndicator(color: GameColors.gold))
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(color: Colors.white54)))
              : p == null
                  ? const SizedBox.shrink()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _relation == 'self' ? _openInventory : null,
                            child: AvatarWidget(
                                avatar: p.avatar, frame: p.frame, size: 96),
                          ),
                        ),
                        if (_relation == 'self') ...[
                          const SizedBox(height: 6),
                          Center(
                            child: TextButton(
                              onPressed: _openInventory,
                              child: const Text('✦ آیتم‌های من'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(p.username,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Center(
                          child: InkWell(
                            onTap: _copyId,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0x4D000000),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: GameColors.line),
                              ),
                              child: Text(
                                  'آیدی: ${faNum(p.publicId)} ⧉ کپی',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.white70)),
                            ),
                          ),
                        ),
                        if (p.badges.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final b in p.badges)
                                if (shopItemById[b] != null) ...[
                                  Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(
                                      color: Color(0x59000000),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(shopItemById[b]!.emoji,
                                        style: const TextStyle(fontSize: 18)),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            for (final s in [
                              ('سطح', faNum(p.level)),
                              ('برد', faNum(p.wins)),
                              ('بازی', faNum(p.matches)),
                              ('درصد برد', '${faNum(p.winPct.round())}٪'),
                            ])
                              Expanded(
                                child: Container(
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 3),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0x4D000000),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(s.$1,
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Colors.white54)),
                                      const SizedBox(height: 2),
                                      Text(s.$2,
                                          style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: GameColors.gold)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (_relation == 'self') ...[
                          const SizedBox(height: 18),
                          _historySection(),
                        ] else ...[
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              if (_relation == 'none')
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () => _friendAct('request'),
                                    style: FilledButton.styleFrom(
                                        backgroundColor: GameColors.gold,
                                        foregroundColor:
                                            const Color(0xFF2A1D00)),
                                    child: const Text('افزودن دوست'),
                                  ),
                                )
                              else
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: const Color(0x40000000),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _relation == 'friend'
                                          ? '✓ دوست هستید'
                                          : 'در انتظار',
                                      style: const TextStyle(
                                          fontSize: 13, color: Colors.white70),
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _openReport,
                                  child: const Text('🚩 گزارش'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
    );
  }

  Widget _historySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('تاریخچه بازی‌ها',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: GameColors.gold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0x4D000000),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    const Text('بهترین رکورد برد پیاپی',
                        style:
                            TextStyle(fontSize: 10, color: Colors.white54)),
                    Text(faNum(_bestStreak),
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: GameColors.gold)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0x4D000000),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    const Text('خالص سکه‌ها',
                        style:
                            TextStyle(fontSize: 10, color: Colors.white54)),
                    Text('${_netCoins > 0 ? '+' : ''}${faNum(_netCoins)}',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: GameColors.gold)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_history.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0x40000000),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text('هنوز بازی آنلاین ثبت نشده است',
                style: TextStyle(fontSize: 12, color: Colors.white54)),
          )
        else
          for (final raw in _history)
            if (raw is Map) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0x40000000),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: raw['won'] == true
                            ? const Color(0xFF1B5E3F)
                            : const Color(0xFF5B1D1D),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(raw['won'] == true ? 'برد' : 'باخت',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${faNum((raw['length'] as num?)?.toInt() ?? 0)} دست'
                        '${raw['mine'] != null ? ' · ${faNum((raw['mine'] as num).toInt())} — ${faNum((raw['theirs'] as num).toInt())}' : ''}'
                        '${raw['left'] == true ? ' · ترک بازی' : ''}',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.white70),
                      ),
                    ),
                    Text('${raw['at'] ?? ''}'.split('T').first,
                        style: const TextStyle(
                            fontSize: 10, color: Colors.white38)),
                  ],
                ),
              ),
            ],
      ],
    );
  }
}

/// Loadout / inventory (web InventoryModal): equip owned cosmetics,
/// toggle badges, locked items show their price.
class InventoryScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final ValueChanged<Me> onMeChanged;

  const InventoryScreen({
    super.key,
    required this.api,
    required this.me,
    required this.onMeChanged,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

const _slots = <(String, String)>[
  ('avatar', 'آواتارها'),
  ('frame', 'قاب‌ها'),
  ('cardback', 'پشت کارت'),
  ('badge', 'نشان‌ها'),
  ('table', 'میزها'),
];

class _InventoryScreenState extends State<InventoryScreen> {
  Set<String>? _owned;
  String _slot = 'avatar';
  String? _busyId;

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
        _owned = {for (final e in (r['owned'] as List? ?? [])) '$e'};
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _owned ??= {});
      showGameToast(context, e is ApiException ? errorFa(e.code) : 'خطا');
    }
  }

  Future<void> _pick(ShopItem item, String state) async {
    if (_busyId != null || state == 'locked') return;
    if (state == 'active' && item.type != 'badge') return;
    setState(() => _busyId = item.id);
    try {
      await widget.api.storeAction(
          state == 'active' ? 'unequip' : 'equip', item.id);
      GameAudio.click();
      final meRes = await widget.api.fetchMe();
      widget.onMeChanged(meRes.me);
      if (!mounted) return;
      showGameToast(context, 'به‌روز شد');
      await _load();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owned = _owned;
    final equipped = _equipped;
    final items = catalog.where((i) => i.type == _slot).toList()
      ..sort((a, b) {
        int rank(ShopItem it) => equipped.contains(it.id)
            ? 0
            : (owned?.contains(it.id) ?? false)
                ? 1
                : 2;
        return rank(a).compareTo(rank(b));
      });
    return GameScreenScaffold(
      title: 'مجموعه من',
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AvatarWidget(avatar: widget.me.avatar, frame: widget.me.frame, size: 48),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.me.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold)),
                    const Text('با انتخاب هر آیتم، همان لحظه پوشیده می‌شود.',
                        style: TextStyle(fontSize: 11, color: Colors.white54)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in _slots)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(s.$2),
                      selected: _slot == s.$1,
                      onSelected: (_) {
                        GameAudio.click();
                        setState(() => _slot = s.$1);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (owned == null)
            const Center(
                child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: GameColors.gold),
            ))
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.78,
              ),
              itemBuilder: (_, idx) {
                final item = items[idx];
                final state = equipped.contains(item.id)
                    ? 'active'
                    : owned.contains(item.id)
                        ? 'owned'
                        : 'locked';
                final status = state == 'active'
                    ? '✓ پوشیده'
                    : state == 'owned'
                        ? 'پوشیدن'
                        : item.price == null
                            ? 'قفل'
                            : '${faNum(item.price!)} 🪙';
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _busyId == null ? () => _pick(item, state) : null,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: GameColors.panel,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: state == 'active'
                              ? GameColors.gold
                              : GameColors.line,
                          width: state == 'active' ? 2 : 1),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                            child: Center(
                                child: ItemPreview(item: item, size: 58))),
                        Text(item.fa,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold)),
                        Text(status,
                            style: TextStyle(
                                fontSize: 10,
                                color: state == 'locked'
                                    ? Colors.white38
                                    : const Color(0xFF7BE0A8))),
                        if (_busyId == item.id)
                          const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
          Text(
            _slot == 'badge'
                ? 'نشان‌ها چندتایی پوشیده می‌شوند (حداکثر ۳ تا). انتخاب یک نشان پوشیده، آن را برمی‌دارد.'
                : 'آیتم‌های قفل‌شده را از فروشگاه بخرید یا با جایزه بگیرید.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: Colors.white38),
          ),
        ],
      ),
    );
  }
}
