import 'dart:async';

import 'package:flutter/services.dart';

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
            : [],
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

  ProfileScreen({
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
  Me? _latestMe; // newest self Me after inventory equips (live)
  // Self match history, lifted here so swapping the popup content
  // to a match detail (_detail) doesn't drop the loaded list.
  List<_HistoryItem>? _histItems;
  int _histBestStreak = 0;
  int _histNetCoins = 0;
  bool _histErr = false;
  _HistoryItem? _detail;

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
      if (_relation == 'self' && _histItems == null) _loadHistory();
    } on ApiException catch (e) {
      if (!mounted) return;
      toastErr(errorFa(e.code));
      safePop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
      toastErr(errorFa('network'));
      safePop(context);
    }
  }

  Future<void> _loadHistory() async {
    try {
      final r = await widget.api.history();
      if (!mounted) return;
      final items = <_HistoryItem>[
        for (final e in (r['items'] as List? ?? []))
          if (e is Map)
            _HistoryItem(
              matchId: (e['matchId'] as num?)?.toInt() ?? 0,
              at: '${e['at'] ?? ''}',
              length: (e['length'] as num?)?.toInt() ?? 0,
              won: e['won'] == true,
              left: e['left'] == true,
              mine: (e['mine'] as num?)?.toInt(),
              theirs: (e['theirs'] as num?)?.toInt(),
              coins: (e['coins'] as num?)?.toInt() ?? 0,
              xp: (e['xp'] as num?)?.toInt() ?? 0,
              fee: (e['fee'] as num?)?.toInt() ?? 0,
            ),
      ];
      setState(() {
        _histItems = items;
        _histBestStreak = (r['bestStreak'] as num?)?.toInt() ?? 0;
        _histNetCoins = (r['netCoins'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      if (mounted) setState(() => _histErr = true);
    }
  }

  /// Silent refetch of the public profile after an equip: updates
  /// the modal header (avatar/frame/badges) in the same session.
  /// Unlike _load, a failure keeps the displayed profile instead
  /// of dismissing the modal.
  Future<void> _refreshProfile() async {
    try {
      final r = await widget.api.profileOf(widget.publicId);
      if (!mounted) return;
      setState(() {
        _profile = _PublicProfile.fromJson(
            Map<String, dynamic>.from(r['profile'] as Map));
        _relation = '${r['relation'] ?? 'none'}';
      });
    } catch (_) {}
  }

  Future<void> _openInventory() async {
    final me = _latestMe ?? widget.me;
    if (me == null) return;
    final before = _latestMe;
    // Forward every equip refresh live: Home's header (and any
    // re-open of this modal) must see the current loadout at once,
    // not the stale snapshot captured when the profile was opened.
    await showInventoryModal(context, widget.api, me, onMeChanged: (m) {
      _latestMe = m;
      widget.onMeChanged?.call(m);
    });
    // The modal header renders the public profile fetched when
    // this modal opened; refresh it so an equip made in the
    // collection is visible here immediately on return.
    if (!identical(before, _latestMe)) await _refreshProfile();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final p = _profile;
    // Web ProfileModal: a centered popup floating over the page with a
    // dim barrier (tap outside to dismiss), panel hugging its content —
    // never a full-screen page with its own background.
    // Dialog-route popup (opened from _openProfile): the route owns
    // the barrier dim + tap-outside dismissal; build only the panel.
    return Align(
      alignment: Alignment.center,
      child: Padding(
        padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.041)
                .clamp(11.0, 16.0)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 448,
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          child: GestureDetector(
            onTap: () {},
            child: glassPanel(
              child: Container(
                padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
                child: SingleChildScrollView(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                              begin: const Offset(0, 0.05),
                              end: Offset.zero)
                          .animate(anim),
                      child: child,
                    ),
                  ),
                  child: p == null
                      ? KeyedSubtree(
                          key: const ValueKey('profile-loading'),
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(child: GameSpinner()),
                          ),
                        )
                      : (_detail != null
                          ? KeyedSubtree(
                              key: ValueKey('match-${_detail!.matchId}'),
                              child: _matchDetail(_detail!),
                            )
                          : KeyedSubtree(
                              key: const ValueKey('profile'),
                              child: _body(p),
                            )),
                ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool gold = false}) {
    // Continuous font tied to the sheet width (380px baseline).
    final w = MediaQuery.sizeOf(context).width;
    final f = (w * 0.033).clamp(11.0, 13.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0x40000000),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: f, color: const Color(0x99FFFFFF))),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  fontSize: f,
                  fontWeight: FontWeight.w800,
                  color: gold ? GameColors.gold : Colors.white)),
        ],
      ),
    );
  }

  /// Compact match summary swapped into the profile popup when a
  /// history row is tapped: result hero + score, then plain stat
  /// rows. Deliberately NOT a play-by-play replay.
  Widget _matchDetail(_HistoryItem it) {
    // Continuous scale tied to the sheet width (380px baseline).
    final w = MediaQuery.sizeOf(context).width;
    final backC = (w * 0.084).clamp(26.0, 32.0);
    final titleF = (w * 0.047).clamp(15.0, 18.0);
    final heroF = (w * 0.053).clamp(17.0, 20.0);
    final bigN = (w * 0.089).clamp(28.0, 34.0);
    final won = it.won;
    final when = faDateTime(
        parseServerDate(it.at) ?? DateTime.now().toUtc());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            GestureDetector(
              onTap: () => setState(() => _detail = null),
              child: Container(
                width: backC,
                height: backC,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0x1AFFFFFF),
                  shape: BoxShape.circle,
                ),
                child: Text('›',
                    style:
                        TextStyle(fontSize: backC * 0.62, color: Colors.white70)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(s('matchDetail'),
                  style: TextStyle(
                      fontSize: titleF,
                      fontWeight: FontWeight.w800,
                      color: GameColors.gold)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          decoration: BoxDecoration(
            color: won
                ? const Color(0x261B5E3F)
                : const Color(0x265B1D1D),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: won
                    ? const Color(0xFF2E7D52)
                    : const Color(0xFF7D2E2E)),
          ),
          child: Column(
            children: [
              Text(won ? s('won') : s('lost'),
                  style: TextStyle(
                      fontSize: heroF,
                      fontWeight: FontWeight.w900,
                      color: won
                          ? const Color(0xFF7BE0A8)
                          : const Color(0xFFFF9C9C))),
              if (it.mine != null && it.theirs != null) ...[
                const SizedBox(height: 10),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Column(
                        children: [
                          Text(s('us'),
                              style: TextStyle(
                                  fontSize: (w * 0.032).clamp(10.5, 12.0),
                                  color: const Color(0x99FFFFFF))),
                          Text(faNum(it.mine!),
                              style: TextStyle(
                                  fontSize: bigN,
                                  fontWeight: FontWeight.w900,
                                  color: won
                                      ? GameColors.gold
                                      : Colors.white)),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Text('–',
                            style: TextStyle(
                                fontSize: (w * 0.053).clamp(17.0, 20.0),
                                color: const Color(0x66FFFFFF))),
                      ),
                      Column(
                        children: [
                          Text(s('them'),
                              style: TextStyle(
                                  fontSize: (w * 0.032).clamp(10.5, 12.0),
                                  color: const Color(0x99FFFFFF))),
                          Text(faNum(it.theirs!),
                              style: TextStyle(
                                  fontSize: bigN,
                                  fontWeight: FontWeight.w900,
                                  color: won
                                      ? Colors.white
                                      : GameColors.gold)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              if (it.left) ...[
                const SizedBox(height: 8),
                Text('ترک زودهنگام',
                    style: TextStyle(
                        fontSize: (w * 0.032).clamp(10.5, 12.0),
                        color: const Color(0xFFFF9C9C))),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _detailRow(s('hands'), sf('hands_n', [faNum(it.length)])),
        if (it.fee > 0) ...[
          const SizedBox(height: 8),
          _detailRow(s('entryFee'), faNum(it.fee)),
        ],
        if (it.coins != 0) ...[
          const SizedBox(height: 8),
          _detailRow(s('coins'), faSigned(it.coins), gold: it.coins > 0),
        ],
        if (it.xp != 0) ...[
          const SizedBox(height: 8),
          _detailRow(s('xp'), '+${faNum(it.xp)}'),
        ],
        const SizedBox(height: 8),
        _detailRow(s('date'), when),
        const SizedBox(height: 16),
        GameButton.gold(
          expand: true,
          onPressed: () {
            final score = (it.mine != null && it.theirs != null)
                ? ' ${faNum(it.mine!)}-${faNum(it.theirs!)}'
                : '';
            Clipboard.setData(ClipboardData(
                    text:
                        '${s('matchDetail')}: ${won ? s('won') : s('lost')}$score • $when'))
                .then((_) => toastOk(s('copied')));
          },
          child: Text(s('shareResult')),
        ),
      ],
    );
  }

  Widget _body(_PublicProfile p) {
    final isSelf = _relation == 'self';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Spacer(),
            GestureDetector(
              onTap: () => safePop(context),
              child: Container(
                width: (MediaQuery.sizeOf(context).width * 0.084)
                    .clamp(26.0, 32.0),
                height: (MediaQuery.sizeOf(context).width * 0.084)
                    .clamp(26.0, 32.0),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Color(0x1AFFFFFF),
                  shape: BoxShape.circle,
                ),
                child: Text('✕',
                    style: TextStyle(
                        fontSize: (MediaQuery.sizeOf(context).width * 0.037)
                            .clamp(11.0, 14.0),
                        color: Colors.white70)),
              ),
            ),
          ],
        ),
        Column(
          children: [
            GestureDetector(
              onTap: isSelf ? _openInventory : null,
              child: AvatarWidget(
                  avatar: p.avatar,
                  frame: p.frame,
                  size: (MediaQuery.sizeOf(context).width * 0.20)
                      .clamp(56.0, 76.0)),
            ),
            if (isSelf) ...[
              SizedBox(height: 16),
              IntrinsicWidth(
                child: GameButton.ghost(
                  onPressed: _openInventory,
                  padding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  minHeight: 0,
                  fontSize: (MediaQuery.sizeOf(context).width * 0.032)
                      .clamp(10.5, 12.0),
                  child: Text(s('items_btn')),
                ),
              ),
            ],
            SizedBox(height: 12),
            Text(p.username,
                style: TextStyle(
                    fontSize: (MediaQuery.sizeOf(context).width * 0.053)
                        .clamp(16.0, 20.0),
                    fontWeight: FontWeight.w900,
                    color: GameColors.textMain)),
            SizedBox(height: 8),
            CopyIdChip(id: p.publicId),
            if (p.badges.isNotEmpty) ...[
              SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final b in p.badges) ...[
                    Builder(builder: (badgeCtx) {
                      final bs = (MediaQuery.sizeOf(badgeCtx).width * 0.095)
                          .clamp(28.0, 36.0);
                      return Container(
                        width: bs,
                        height: bs,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Color(0x59000000),
                          shape: BoxShape.circle,
                          border: Border.all(color: GameColors.gold2),
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'assets/badges/$b.webp',
                            width: bs,
                            height: bs,
                            fit: BoxFit.cover,
                            cacheWidth:
                                (bs * MediaQuery.of(badgeCtx).devicePixelRatio)
                                    .round(),
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, __, ___) => Center(
                              child: Text(shopItemById[b]?.emoji ?? '✦',
                                  style: TextStyle(
                                      fontSize: bs * 0.5, height: 1)),
                            ),
                          ),
                        ),
                      );
                    }),
                    if (b != p.badges.last) SizedBox(width: 6),
                  ],
                ],
              ),
            ],
            SizedBox(height: 12),
            Row(
              children: [
                _stat(s('level'), faNum(p.level)),
                _stat(s('wins'), faNum(p.wins)),
                _stat(s('matches'), faNum(p.matches)),
                _stat(s('winPct'), sf('percent', [faNum(p.winPct.round())])),
              ],
            ),
            SizedBox(height: 12),
            if (isSelf)
              _MatchHistory(
                items: _histItems,
                bestStreak: _histBestStreak,
                netCoins: _histNetCoins,
                err: _histErr,
                onSelect: (it) => setState(() => _detail = it),
              )
            else
              _actions(),
          ],
        ),
      ],
    );
  }

  Widget _stat(String label, String value) {
    // Continuous fonts tied to the sheet width (380px baseline).
    final w = MediaQuery.sizeOf(context).width;
    final labF = (w * 0.026).clamp(9.0, 10.0);
    final valF = (w * 0.037).clamp(12.0, 14.0);
    return Expanded(
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 2),
        padding: EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Color(0x4D000000),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: labF, color: Color(0x8CFFFFFF))),
            Text(value,
                style: TextStyle(
                    fontSize: valF,
                    fontWeight: FontWeight.w900,
                    color: GameColors.gold)),
          ],
        ),
      ),
    );
  }

  Widget _actions() {
    // Continuous font tied to the sheet width (380px baseline).
    final actF = (MediaQuery.sizeOf(context).width * 0.037)
        .clamp(12.0, 14.0);
    return Row(
      children: [
        Expanded(
          child: _relation == 'none'
              ? GameButton.gold(
                  fontSize: actF,
                  onPressed: () async {
                    try {
                      await widget.api.friendAction('request', widget.publicId);
                      GameAudio.click();
                      toastOk(s('friendSent'));
                      _load();
                    } on ApiException catch (e) {
                      toastErr(errorFa(e.code));
                    } catch (_) {
                      toastErr(errorFa('network'));
                    }
                  },
                  child: Text(s('addFriend')),
                )
              : GameButton.ghost(
                  fontSize: actF,
                  onPressed: null,
                  child: Text(_relation == 'friend'
                      ? s('friend_mark')
                      : s('pending')),
                ),
        ),
        SizedBox(width: 8),
        Expanded(
          child: GameButton.ghost(
            fontSize: actF,
            onPressed: () => _report(),
            child: Text(s('report_btn')),
          ),
        ),
      ],
    );
  }

  Future<void> _report() async {
    await showGameModal<void>(
      context,
      title: s('reportTitle'),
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

  List<(String, String)> get _cats => <(String, String)>[
    ('cheating', s('reportCheating')),
    ('malicious', s('reportMalicious')),
    ('username', s('reportUsername')),
    ('bug_exploit', s('report_bug')),
    ('other', s('reportOther')),
  ];

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous fonts tied to the sheet width (380px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final catF = (sheetW * 0.037).clamp(12.0, 14.0);
    final icoS = (sheetW * 0.047).clamp(14.0, 18.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (v, label) in _cats) ...[
          GestureDetector(
            onTap: () => setState(() => _cat = v),
            child: Container(
              padding:
                  EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _cat == v
                    ? GameColors.gold.withAlpha(51)
                    : Color(0x40000000),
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
                    size: icoS,
                    color:
                        _cat == v ? GameColors.gold : Color(0x80FFFFFF),
                  ),
                  SizedBox(width: 12),
                  Text(label,
                      style: TextStyle(fontSize: catF)),
                ],
              ),
            ),
          ),
          SizedBox(height: 6),
        ],
        SizedBox(height: 6),
        TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
          controller: _note,
          maxLength: 300,
          maxLines: 2,
          enableSuggestions: false,
          autocorrect: false,
          decoration: gameInputDecoration(s('reportNote')),
        ),
        SizedBox(height: 12),
        GameButton.gold(
          expand: true,
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    await widget.api
                        .reportUser(widget.publicId, _cat, _note.text);
                    toastOk(s('reportSent'));
                    if (mounted) safePop(context);
                  } on ApiException catch (e) {
                    toastErr(errorFa(e.code));
                  } catch (_) {
                    toastErr(errorFa('network'));
                  }
                  if (mounted) setState(() => _busy = false);
                },
          child: Text(s('report')),
        ),
      ],
    );
  }
}

class _MatchHistory extends StatelessWidget {
  final List<_HistoryItem>? items;
  final int bestStreak;
  final int netCoins;
  final bool err;
  final ValueChanged<_HistoryItem>? onSelect;

  const _MatchHistory({
    super.key,
    required this.items,
    required this.bestStreak,
    required this.netCoins,
    required this.err,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Local copy: final fields don't type-promote, locals do —
    // the null guard below must promote `items` for the list uses.
    final items = this.items;
    // Continuous fonts tied to the sheet width (380px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final histTitleF = (sheetW * 0.037).clamp(12.0, 14.0);
    final bodyF = (sheetW * 0.032).clamp(10.5, 12.0);
    if (err) {
      return Text(s('errors'),
          style: TextStyle(fontSize: bodyF, color: Color(0x80FFFFFF)));
    }
    if (items == null) return GameSpinner();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s('history'),
              style: TextStyle(
                  fontSize: histTitleF,
                  fontWeight: FontWeight.w800,
                  color: GameColors.gold)),
          SizedBox(height: 8),
          if (items.isEmpty)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Color(0x40000000),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(s('historyEmpty'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: bodyF, color: Color(0x8CFFFFFF))),
            )
          else ...[
            Row(
              children: [
                _tile(context, s('bestStreak'), faNum(bestStreak)),
                SizedBox(width: 8),
                _tile(
                  context,
                  s('netCoins'),
                  faSigned(netCoins),
                  ltr: true,
                ),
              ],
            ),
            SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 224),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final it in items) ...[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onSelect == null ? null : () => onSelect!(it),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Color(0x40000000),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Container(
                            constraints:
                                BoxConstraints(minWidth: 24),
                            padding:
                                EdgeInsets.symmetric(horizontal: 8),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: it.won
                                  ? Color(0xFF1B5E3F)
                                  : Color(0xFF5B1D1D),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(it.won ? s('won') : s('lost'),
                                style: TextStyle(
                                    fontSize: bodyF,
                                    fontWeight: FontWeight.w900,
                                    color: it.won
                                        ? Color(0xFF7BE0A8)
                                        : Color(0xFFFF9C9C))),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              sf('hands_n', [faNum(it.length)]) +
                              '${it.mine != null && it.theirs != null ? ' · ${faNum(it.mine!)}–${faNum(it.theirs!)}' : ''}'
                              '${it.left ? ' · ترک زودهنگام' : ''}',
                              style: TextStyle(
                                  fontSize: bodyF, color: Color(0xCCFFFFFF)),
                            ),
                          ),
                          Text(
                            faDateTime(parseServerDate(it.at) ??
                                DateTime.now().toUtc()),
                            style: TextStyle(
                                fontSize: bodyF, color: Color(0x73FFFFFF)),
                          ),
                        ],
                        ),
                      ),
                    ),
                    SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tile(BuildContext ctx, String label, String value,
      {bool ltr = false}) {
    // Continuous fonts tied to the sheet width (380px baseline).
    final w = MediaQuery.sizeOf(ctx).width;
    final labF = (w * 0.026).clamp(9.0, 10.0);
    final valF = (w * 0.037).clamp(12.0, 14.0);
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Color(0x4D000000),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: labF, color: Color(0x8CFFFFFF))),
            Directionality(
              textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
              child: Text(value,
                  style: TextStyle(
                      fontSize: valF,
                      fontWeight: FontWeight.w900,
                      color: GameColors.gold)),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryItem {
  final int matchId;
  final String at;
  final int length;
  final bool won;
  final bool left;
  final int? mine;
  final int? theirs;
  final int coins;
  final int xp;
  final int fee;

  const _HistoryItem({
    required this.matchId,
    required this.at,
    required this.length,
    required this.won,
    required this.left,
    this.mine,
    this.theirs,
    this.coins = 0,
    this.xp = 0,
    this.fee = 0,
  });
}

// ---------------------------------------------------------------------------
// Inventory (web InventoryModal): sheet modal with slot tabs + grid.
// ---------------------------------------------------------------------------

Future<Me?> showInventoryModal(
    BuildContext context, ApiClient api, Me me,
    {ValueChanged<Me>? onMeChanged}) async {
  Me? latest;
  await showGameModal<Me>(
    context,
    title: s('collection'),
    wide: true,
    sheet: true,
    child: _InventoryBody(
      api: api,
      me: me,
      onMeChanged: (m) {
        latest = m;
        onMeChanged?.call(m);
      },
    ),
  );
  return latest;
}

List<(String, String, String)> get _slots => <(String, String, String)>[
  ('avatar', s('avatars'), '♟'),
  ('frame', s('frames'), '◉'),
  ('cardback', s('cardBacks'), '▤'),
  ('badge', s('badges'), '✦'),
];

const _previewSize = <String, double>{
  'avatar': 58,
  'frame': 40,
  'cardback': 58,
  'badge': 58,
};

class _InventoryBody extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final ValueChanged<Me>? onMeChanged;
  const _InventoryBody({required this.api, required this.me, this.onMeChanged});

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
      final owned = (r['owned'] as List?) ?? [];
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
      // Propagate immediately so Home/profile never show the old
      // loadout until the next app restart.
      widget.onMeChanged?.call(r.me);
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
      toastOk(s('loadoutUpdated'));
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
    LangScope.of(context);
    final equipped = _equipped;
    final items = catalog.where((i) => i.type == _slot).toList()
      ..sort((a, b) => _stateOf(a).compareTo(_stateOf(b)));
    // Continuous scale tied to the sheet width (380px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final orientScale = (sheetW / 380).clamp(0.72, 1.0);
    final previewSize =
        ((_previewSize[_slot] ?? 58) * orientScale).clamp(30.0, 58.0);

    return Column(
      children: [
        // owner row
        Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Row(
            children: [
              AvatarWidget(
                  avatar: _me.avatar,
                  frame: _me.frame,
                  size: (sheetW * 0.126).clamp(36.0, 48.0)),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_me.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: (sheetW * 0.037).clamp(12.0, 14.0),
                            fontWeight: FontWeight.w800,
                            color: GameColors.textMain)),
                    SizedBox(height: 3),
                    Text(s('loadoutHint'),
                        style: TextStyle(
                            fontSize: (sheetW * 0.029).clamp(9.5, 11.0),
                            color: Color(0x8CFFFFFF))),
                  ],
                ),
              ),
            ],
          ),
        ),
        // slot tabs
        Container(
          decoration: BoxDecoration(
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
              ? Center(child: GameSpinner())
              : LayoutBuilder(
                  builder: (context, c) {
                    final cols =
                        (c.maxWidth / 108).floor().clamp(2, 6);
                    return GridView.count(
                      key: ValueKey(_slot),
                      crossAxisCount: cols,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      padding: EdgeInsets.only(top: 12),
                      // Taller cells as the effective font scale
                      // grows so tile text never clips.
                      childAspectRatio: 0.82 /
                          MediaQuery.textScalerOf(context)
                              .scale(1)
                              .clamp(1.0, 1.8)
                              .toDouble(),
                      children: [
                        for (final item in items)
                          _tile(item, _stateOf(item), previewSize),
                      ],
                    );
                  },
                ),
        ),
        Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            (_slot == 'badge'
                    ? s('badge_limit')
                    : '') +
                s('collectionNote'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: (sheetW * 0.026).clamp(9.0, 10.0),
                color: Color(0x66FFFFFF),
                height: 1.6),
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
    // Continuous sizes tied to the sheet width (380px baseline).
    final sheetW2 = MediaQuery.sizeOf(context).width;
    final size = ((_previewSize[type] ?? 58) * (sheetW2 / 380).clamp(0.72, 1.0))
        .clamp(30.0, 58.0);
    final boxS = (sheetW2 * 0.105).clamp(30.0, 40.0);
    final labF = (sheetW2 * 0.026).clamp(9.0, 10.0);
    return GestureDetector(
      onTap: () {
        GameAudio.click();
        setState(() => _slot = type);
      },
      child: Container(
        padding: EdgeInsets.fromLTRB(2, 6, 2, 6),
        decoration: BoxDecoration(
          color: selected ? null : Color(0x38000000),
          gradient: selected
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFF6DC96), GameColors.gold],
                )
              : null,
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              width: boxS,
              height: boxS,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Color(0xBF140B06),
                borderRadius: BorderRadius.circular(9.6),
              ),
              child: wornItem != null
                  ? Transform.scale(
                      scale: 0.55,
                      child: ItemPreview(item: wornItem, size: size),
                    )
                  : Text(icon,
                      style: TextStyle(
                          fontSize: boxS * 0.4, color: Color(0xFFF2D48A))),
            ),
            SizedBox(height: 3),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: labF,
                    fontWeight: FontWeight.w800,
                    color: selected
                        ? Color(0xFF2A1D00)
                        : Color(0xA6FFFFFF))),
          ],
        ),
      ),
    );
  }

  Widget _tile(ShopItem item, int state, double previewSize) {
    // Continuous fonts tied to the sheet width (380px baseline).
    final sheetW3 = MediaQuery.sizeOf(context).width;
    final nameF = (sheetW3 * 0.029).clamp(10.0, 11.0);
    final smallF = (sheetW3 * 0.026).clamp(9.0, 10.0);
    final busy = _busyId == item.id;
    final locked = state == 2;
    final active = state == 0;
    Widget stage = ItemPreview(item: item, size: previewSize);
    if (locked) {
      stage = Opacity(
        opacity: 0.45,
        child: ColorFiltered(
          colorFilter: ColorFilter.matrix([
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
      statusText = s('equipped');
    } else if (state == 1) {
      statusText = s('equip');
    } else if (item.price != null) {
      statusText = '';
      statusWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(faNum(item.price!),
              style: TextStyle(fontSize: smallF)),
          SizedBox(width: 3),
          Coin(size: smallF + 1),
        ],
      );
    } else {
      statusText = s('locked');
    }

    return GestureDetector(
      onTap: locked ? null : () => _pick(item, state),
      child: Container(
        padding: EdgeInsets.fromLTRB(6, 8, 6, 7),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: active
                ? [Color(0x33ECBF62), Color(0x99602414)]
                : [Color(0x8C3C2414), Color(0xB3140B06)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active
                ? GameColors.gold
                : Color(0x17FFFFFF),
          ),
          boxShadow: active
              ? [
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
                  height: (previewSize * 1.25).clamp(48.0, 72.0),
                  child: Center(child: stage),
                ),
                SizedBox(height: 3),
                Text(item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: nameF,
                        fontWeight: FontWeight.w700,
                        color: locked
                            ? Color(0x99FFFFFF)
                            : Colors.white)),
                SizedBox(height: 3),
                if (statusWidget != null)
                  statusWidget
                else
                  Text(statusText,
                      style: TextStyle(
                          fontSize: smallF,
                          fontWeight: FontWeight.w700,
                          color: active
                              ? Color(0xFF8CE0A7)
                              : Color(0x80FFFFFF))),
              ],
            ),
            PositionedDirectional(
              top: -2,
              end: 0,
              child: Text(active ? '✓' : (locked ? '🔒' : ''),
                  style: TextStyle(fontSize: smallF)),
            ),
            if (busy)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Color(0xA6000000),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Text('…',
                      style: TextStyle(color: Colors.white70)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
