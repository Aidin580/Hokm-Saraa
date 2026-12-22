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

/// Public profile (web ProfileModal) presented as a centered panel:
/// avatar (self → inventory), badges, stat tiles, match history for
/// self, friend actions + report for others.
class ProfileScreen extends StatefulWidget {
  final ApiClient api;
  final int publicId;
  final Me? me;
  final ValueChanged<Me>? onMeChanged;

  const ProfileScreen({
    super.key,
    required this.api,
    required this.publicId,
    this.me,
    this.onMeChanged,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  _PublicProfile? _profile;
  String? _relation;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.profileOf(widget.publicId);
      if (!mounted) return;
      setState(() {
        _profile = _PublicProfile.fromJson(
            Map<String, dynamic>.from(r['profile'] as Map));
        _relation = '${r['relation'] ?? 'none'}';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      toastErr(errorFa(e.code));
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
      toastErr(errorFa('network'));
      Navigator.of(context).pop();
    }
  }

  Future<void> _openInventory() async {
    final me = widget.me;
    if (me == null) return;
    final updated = await showInventoryModal(context, widget.api, me);
    if (updated != null) widget.onMeChanged?.call(updated);
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    // Web ProfileModal: a centered popup floating over the page with a
    // dim barrier (tap outside to dismiss), panel hugging its content —
    // never a full-screen page with its own background.
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: Container(
        color: const Color(0xB3000000), // black/70 barrier
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 448,
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          child: GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: panelDecoration(),
              child: SingleChildScrollView(
                child: p == null
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: GameSpinner()),
                      )
                    : _body(p),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(_PublicProfile p) {
    final isSelf = _relation == 'self';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Spacer(),
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0x1AFFFFFF),
                  shape: BoxShape.circle,
                ),
                child: const Text('✕',
                    style: TextStyle(fontSize: 14, color: Colors.white70)),
              ),
            ),
          ],
        ),
        Column(
          children: [
            GestureDetector(
              onTap: isSelf ? _openInventory : null,
              child: AvatarWidget(avatar: p.avatar, frame: p.frame, size: 96),
            ),
            if (isSelf) ...[
              const SizedBox(height: 16),
              IntrinsicWidth(
                child: GameButton.ghost(
                  onPressed: _openInventory,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  minHeight: 0,
                  fontSize: 12,
                  child: const Text('✦ اقلام'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(p.username,
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: GameColors.textMain)),
            const SizedBox(height: 8),
            CopyIdChip(id: p.publicId),
            if (p.badges.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final b in p.badges) ...[
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0x59000000),
                        shape: BoxShape.circle,
                        border: Border.all(color: GameColors.gold2),
                      ),
                      child: Text(shopItemById[b]?.emoji ?? '✦',
                          style: const TextStyle(fontSize: 18, height: 1)),
                    ),
                    if (b != p.badges.last) const SizedBox(width: 6),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                _stat('سطح', faNum(p.level)),
                _stat('برد', faNum(p.wins)),
                _stat('بازی', faNum(p.matches)),
                _stat('درصد برد', '${faNum(p.winPct.round())}٪'),
              ],
            ),
            const SizedBox(height: 12),
            if (isSelf)
              _MatchHistory(api: widget.api)
            else
              _actions(),
          ],
        ),
      ],
    );
  }

  Widget _stat(String label, String value) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0x4D000000),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 10, color: Color(0x8CFFFFFF))),
            Text(value,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: GameColors.gold)),
          ],
        ),
      ),
    );
  }

  Widget _actions() {
    return Row(
      children: [
        Expanded(
          child: _relation == 'none'
              ? GameButton.gold(
                  fontSize: 14,
                  onPressed: () async {
                    try {
                      await widget.api.friendAction('request', widget.publicId);
                      GameAudio.click();
                      toastOk('درخواست ارسال شد');
                      _load();
                    } on ApiException catch (e) {
                      toastErr(errorFa(e.code));
                    } catch (_) {
                      toastErr(errorFa('network'));
                    }
                  },
                  child: const Text('افزودن دوست'),
                )
              : GameButton.ghost(
                  fontSize: 14,
                  onPressed: null,
                  child: Text(_relation == 'friend'
                      ? '✓ دوست'
                      : 'در انتظار'),
                ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GameButton.ghost(
            fontSize: 14,
            onPressed: () => _report(),
            child: const Text('🚩 گزارش'),
          ),
        ),
      ],
    );
  }

  Future<void> _report() async {
    await showGameModal<void>(
      context,
      title: 'گزارش بازیکن',
      child: _ReportBody(api: widget.api, publicId: widget.publicId),
    );
  }
}

class _ReportBody extends StatefulWidget {
  final ApiClient api;
  final int publicId;
  const _ReportBody({required this.api, required this.publicId});

  @override
  State<_ReportBody> createState() => _ReportBodyState();
}

class _ReportBodyState extends State<_ReportBody> {
  String _cat = 'cheating';
  final _note = NoComposingUnderlineController();
  bool _busy = false;

  static const _cats = <(String, String)>[
    ('cheating', 'تقلب یا دستکاری بازی'),
    ('malicious', 'رفتار مخرب / خراب‌کردن بازی'),
    ('username', 'نام کاربری نامناسب'),
    ('bug_exploit', 'استفاده از باگ'),
    ('other', 'سایر'),
  ];

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (v, label) in _cats) ...[
          GestureDetector(
            onTap: () => setState(() => _cat = v),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _cat == v
                    ? GameColors.gold.withAlpha(51)
                    : const Color(0x40000000),
                borderRadius: BorderRadius.circular(12),
                border: _cat == v
                    ? Border.all(color: GameColors.gold)
                    : null,
              ),
              child: Row(
                children: [
                  Icon(
                    _cat == v
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 18,
                    color:
                        _cat == v ? GameColors.gold : const Color(0x80FFFFFF),
                  ),
                  const SizedBox(width: 12),
                  Text(label,
                      style: const TextStyle(fontSize: 14)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 6),
        TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
          controller: _note,
          maxLength: 300,
          maxLines: 2,
          enableSuggestions: false,
          autocorrect: false,
          decoration: gameInputDecoration('توضیح کوتاه (اختیاری)'),
        ),
        const SizedBox(height: 12),
        GameButton.gold(
          expand: true,
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    await widget.api
                        .reportUser(widget.publicId, _cat, _note.text);
                    toastOk('گزارش برای ناظران ارسال شد');
                    if (mounted) Navigator.of(context).pop();
                  } on ApiException catch (e) {
                    toastErr(errorFa(e.code));
                  } catch (_) {
                    toastErr(errorFa('network'));
                  }
                  if (mounted) setState(() => _busy = false);
                },
          child: const Text('گزارش'),
        ),
      ],
    );
  }
}

class _MatchHistory extends StatefulWidget {
  final ApiClient api;
  const _MatchHistory({required this.api});

  @override
  State<_MatchHistory> createState() => _MatchHistoryState();
}

class _HistoryItem {
  final int matchId;
  final String at;
  final int length;
  final bool won;
  final bool left;
  final int? mine;
  final int? theirs;

  const _HistoryItem({
    required this.matchId,
    required this.at,
    required this.length,
    required this.won,
    required this.left,
    this.mine,
    this.theirs,
  });
}

class _MatchHistoryState extends State<_MatchHistory> {
  List<_HistoryItem>? _items;
  int _bestStreak = 0;
  int _netCoins = 0;
  bool _err = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.history();
      if (!mounted) return;
      final items = <_HistoryItem>[
        for (final e in (r['items'] as List? ?? const []))
          if (e is Map)
            _HistoryItem(
              matchId: (e['matchId'] as num?)?.toInt() ?? 0,
              at: '${e['at'] ?? ''}',
              length: (e['length'] as num?)?.toInt() ?? 0,
              won: e['won'] == true,
              left: e['left'] == true,
              mine: (e['mine'] as num?)?.toInt(),
              theirs: (e['theirs'] as num?)?.toInt(),
            ),
      ];
      setState(() {
        _items = items;
        _bestStreak = (r['bestStreak'] as num?)?.toInt() ?? 0;
        _netCoins = (r['netCoins'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      if (mounted) setState(() => _err = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_err) {
      return const Text('مشکلی پیش آمد',
          style: TextStyle(fontSize: 12, color: Color(0x80FFFFFF)));
    }
    final items = _items;
    if (items == null) return const GameSpinner();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('تاریخچه‌ی بازی‌ها',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: GameColors.gold)),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x40000000),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text('هنوز بازی آنلاینی تمام نشده است.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0x8CFFFFFF))),
            )
          else ...[
            Row(
              children: [
                _tile('بیشترین برد پیاپی', faNum(_bestStreak)),
                const SizedBox(width: 8),
                _tile(
                  'سود و زیان سکه (آنلاین)',
                  faSigned(_netCoins),
                  ltr: true,
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 224),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final it in items) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0x40000000),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Container(
                            constraints:
                                const BoxConstraints(minWidth: 24),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 8),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: it.won
                                  ? const Color(0xFF1B5E3F)
                                  : const Color(0xFF5B1D1D),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(it.won ? 'بردید' : 'باختید',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: it.won
                                        ? const Color(0xFF7BE0A8)
                                        : const Color(0xFFFF9C9C))),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${faNum(it.length)} دست'
                              '${it.mine != null && it.theirs != null ? ' · ${faNum(it.mine!)}–${faNum(it.theirs!)}' : ''}'
                              '${it.left ? ' · ترک زودهنگام' : ''}',
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xCCFFFFFF)),
                            ),
                          ),
                          Text(
                            faDateTime(parseServerDate(it.at) ??
                                DateTime.now().toUtc()),
                            style: const TextStyle(
                                fontSize: 12, color: Color(0x73FFFFFF)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tile(String label, String value, {bool ltr = false}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0x4D000000),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 10, color: Color(0x8CFFFFFF))),
            Directionality(
              textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
              child: Text(value,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: GameColors.gold)),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Inventory (web InventoryModal): sheet modal with slot tabs + grid.
// ---------------------------------------------------------------------------

Future<Me?> showInventoryModal(
    BuildContext context, ApiClient api, Me me) async {
  return showGameModal<Me>(
    context,
    title: 'کلکسیون من',
    wide: true,
    sheet: true,
    child: _InventoryBody(api: api, me: me),
  );
}

const _slots = <(String, String, String)>[
  ('avatar', 'آواتارها', '♟'),
  ('frame', 'قاب‌ها', '◉'),
  ('cardback', 'پشت کارت', '▤'),
  ('badge', 'نشان‌ها', '✦'),
  ('table', 'میزها', '▱'),
];

const _previewSize = <String, double>{
  'avatar': 58,
  'frame': 40,
  'cardback': 58,
  'badge': 58,
  'table': 58,
};

class _InventoryBody extends StatefulWidget {
  final ApiClient api;
  final Me me;
  const _InventoryBody({required this.api, required this.me});

  @override
  State<_InventoryBody> createState() => _InventoryBodyState();
}

class _InventoryBodyState extends State<_InventoryBody> {
  late Me _me;
  Set<String>? _owned;
  String _slot = 'avatar';
  String? _busyId;

  Set<String> get _equipped => {
        _me.avatar,
        _me.frame,
        _me.cardBack,
        _me.tableSkin,
        ..._me.badges,
      };

  @override
  void initState() {
    super.initState();
    _me = widget.me;
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.storeState();
      final owned = (r['owned'] as List?) ?? const [];
      if (!mounted) return;
      setState(() => _owned = owned.map((e) => '$e').toSet());
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException) toastErr(errorFa(e.code));
      setState(() => _owned ??= {});
    }
  }

  Future<void> _refreshMe() async {
    try {
      final r = await widget.api.fetchMe();
      if (!mounted) return;
      setState(() => _me = r.me);
    } catch (_) {}
  }

  int _stateOf(ShopItem item) {
    if (_equipped.contains(item.id)) return 0; // active
    if (_owned?.contains(item.id) ?? false) return 1; // owned
    return 2; // locked
  }

  Future<void> _pick(ShopItem item, int state) async {
    if (_busyId != null || state == 2) return;
    if (state == 0 && item.type != 'badge') return;
    setState(() => _busyId = item.id);
    try {
      await widget.api
          .storeAction(state == 0 ? 'unequip' : 'equip', item.id);
      GameAudio.click();
      await _refreshMe();
      await _load();
      toastOk('تجهیزات به‌روزرسانی شد');
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
      GameAudio.error();
    } catch (_) {
      toastErr(errorFa('network'));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final equipped = _equipped;
    final items = catalog.where((i) => i.type == _slot).toList()
      ..sort((a, b) => _stateOf(a).compareTo(_stateOf(b)));
    final previewSize = _previewSize[_slot] ?? 58;

    return Column(
      children: [
        // owner row
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Row(
            children: [
              AvatarWidget(avatar: _me.avatar, frame: _me.frame, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_me.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: GameColors.textMain)),
                    const SizedBox(height: 3),
                    const Text('ظاهر تو در بازی',
                        style: TextStyle(
                            fontSize: 11, color: Color(0x8CFFFFFF))),
                  ],
                ),
              ),
            ],
          ),
        ),
        // slot tabs
        Container(
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Color(0xFFB8893F), width: 2),
            ),
          ),
          child: Row(
            children: [
              for (final (type, label, icon) in _slots)
                Expanded(child: _slotTab(type, label, icon, equipped)),
            ],
          ),
        ),
        // scrollable grid
        Expanded(
          child: _owned == null
              ? const Center(child: GameSpinner())
              : LayoutBuilder(
                  builder: (context, c) {
                    final cols =
                        (c.maxWidth / 108).floor().clamp(2, 6);
                    return GridView.count(
                      key: ValueKey(_slot),
                      crossAxisCount: cols,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      padding: const EdgeInsets.only(top: 12),
                      childAspectRatio: 0.82,
                      children: [
                        for (final item in items)
                          _tile(item, _stateOf(item), previewSize),
                      ],
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            (_slot == 'badge'
                    ? 'حداکثر ۳ نشان را هم‌زمان می‌توانی بپوشی. '
                    : '') +
                'آیتم‌های قفل‌شده پس از خرید یا دریافت از فروشگاه، جوایز روزانه یا بسته‌ها باز می‌شوند.',
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 10, color: Color(0x66FFFFFF), height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _slotTab(String type, String label, String icon, Set<String> equipped) {
    final selected = _slot == type;
    final worn = catalog
        .where((i) => i.type == type && equipped.contains(i.id))
        .toList();
    final wornItem = worn.isEmpty ? null : worn.first;
    final size = _previewSize[type] ?? 58;
    return GestureDetector(
      onTap: () {
        GameAudio.click();
        setState(() => _slot = type);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
        decoration: BoxDecoration(
          color: selected ? null : const Color(0x38000000),
          gradient: selected
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFF6DC96), GameColors.gold],
                )
              : null,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xBF140B06),
                borderRadius: BorderRadius.circular(9.6),
              ),
              child: wornItem != null
                  ? Transform.scale(
                      scale: 0.55,
                      child: ItemPreview(item: wornItem, size: size),
                    )
                  : Text(icon,
                      style: const TextStyle(
                          fontSize: 16, color: Color(0xFFF2D48A))),
            ),
            const SizedBox(height: 3),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: selected
                        ? const Color(0xFF2A1D00)
                        : const Color(0xA6FFFFFF))),
          ],
        ),
      ),
    );
  }

  Widget _tile(ShopItem item, int state, double previewSize) {
    final busy = _busyId == item.id;
    final locked = state == 2;
    final active = state == 0;
    Widget stage = ItemPreview(item: item, size: previewSize);
    if (locked) {
      stage = Opacity(
        opacity: 0.45,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            0.33, 0.33, 0.33, 0, 0, //
            0.33, 0.33, 0.33, 0, 0, //
            0.33, 0.33, 0.33, 0, 0, //
            0, 0, 0, 1, 0,
          ]),
          child: stage,
        ),
      );
    }
    final String statusText;
    Widget? statusWidget;
    if (active) {
      statusText = 'در حال استفاده';
    } else if (state == 1) {
      statusText = 'استفاده';
    } else if (item.price != null) {
      statusText = '';
      statusWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(faNum(item.price!),
              style: const TextStyle(fontSize: 10)),
          const SizedBox(width: 3),
          const Coin(size: 11),
        ],
      );
    } else {
      statusText = 'قفل';
    }

    return GestureDetector(
      onTap: locked ? null : () => _pick(item, state),
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 7),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: active
                ? const [Color(0x33ECBF62), Color(0x99602414)]
                : const [Color(0x8C3C2414), Color(0xB3140B06)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active
                ? GameColors.gold
                : const Color(0x17FFFFFF),
          ),
          boxShadow: active
              ? const [
                  BoxShadow(
                      color: Color(0x26ECBF62),
                      blurRadius: 9,
                      spreadRadius: 1),
                ]
              : null,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              children: [
                SizedBox(
                  height: 72,
                  child: Center(child: stage),
                ),
                const SizedBox(height: 3),
                Text(item.fa,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: locked
                            ? const Color(0x99FFFFFF)
                            : Colors.white)),
                const SizedBox(height: 3),
                if (statusWidget != null)
                  statusWidget
                else
                  Text(statusText,
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: active
                              ? const Color(0xFF8CE0A7)
                              : const Color(0x80FFFFFF))),
              ],
            ),
            PositionedDirectional(
              top: -2,
              end: 0,
              child: Text(active ? '✓' : (locked ? '🔒' : ''),
                  style: const TextStyle(fontSize: 10)),
            ),
            if (busy)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xA6000000),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: const Text('…',
                      style: TextStyle(color: Colors.white70)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
