import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import 'game_cards.dart';
import 'ui_kit.dart';
import '../core/strings.dart';

/// Daily 7-day reward modal (web DailyModal): wide modal, 4-col grid,
/// day 7 spans 2, current day gold ring, check on done cells.
Future<bool?> showDailyDialog(BuildContext context, ApiClient api,
    {List<DailyReward>? fallbackRewards}) async {
  return showGameModal<bool>(
    context,
    title: s('dailyTitle'),
    wide: true,
    child: _DailyBody(api: api, fallbackRewards: fallbackRewards),
  );
}

class _DailyBody extends StatefulWidget {
  final ApiClient api;
  final List<DailyReward>? fallbackRewards;
  const _DailyBody({required this.api, this.fallbackRewards});

  @override
  State<_DailyBody> createState() => _DailyBodyState();
}

class _DailyBodyState extends State<_DailyBody> {
  DailyStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await widget.api.dailyStatus();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      if (!mounted) return;
      // safePop: if the user already dismissed the dialog
      // (barrier/X) while this load was in flight, a plain pop
      // here would remove the page underneath -> black screen.
      safePop(context, false);
    }
  }

  Future<void> _claim() async {
    setState(() => _busy = true);
    try {
      await widget.api.claimDaily();
      GameAudio.coin();
      toastOk(s('claimed'));
      final status = await widget.api.dailyStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _busy = false;
      });
      await Future<void>.delayed(Duration(milliseconds: 900));
      if (!mounted) return;
      // The user may have dismissed the dialog (barrier/X)
      // during the celebration delay; safePop turns this second
      // close into a no-op instead of popping the home page
      // underneath (which left a black screen).
      safePop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'already_claimed') {
        // The reward is already in (e.g. a duplicated submission
        // raced it server-side): refresh and close like a success
        // instead of dead-ending on the error toast.
        try {
          final status = await widget.api.dailyStatus();
          if (!mounted) return;
          setState(() {
            _status = status;
            _busy = false;
          });
        } catch (_) {
          setState(() => _busy = false);
        }
        safePop(context, true);
        return;
      }
      setState(() => _busy = false);
      toastErr(errorFa(e.code));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
    }
  }

  Widget _cell(int i, DailyReward r, {int span = 1}) {
    // Continuous sizes tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final dayF = (sheetW * 0.028).clamp(9.5, 11.0);
    final prevH = (sheetW * 0.092).clamp(28.0, 36.0);
    final prevS = (sheetW * 0.087).clamp(26.0, 34.0);
    final coinF = (sheetW * 0.067).clamp(20.0, 24.0);
    final amtF = (sheetW * 0.036).clamp(12.0, 14.0);
    final itemF = (sheetW * 0.026).clamp(9.0, 10.0);
    final st = _status;
    final done = st != null &&
        (i < st.stage || (!st.available && i == st.stage - 1));
    final cur = st != null && st.available && i == st.stage;
    final item = r.item == null ? null : shopItemById[r.item!];
    return Expanded(
      flex: span,
      child: Container(
        padding: EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: cur ? Color(0x40ECBF62) : Color(0x4D000000),
          borderRadius: BorderRadius.circular(16),
          border: cur ? Border.all(color: GameColors.gold, width: 2) : null,
        ),
        child: Opacity(
          opacity: done ? 0.55 : 1,
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(sf('day_n', [faNum(i + 1)]),
                      style: TextStyle(
                          fontSize: dayF, color: Color(0xB3FFFFFF))),
                  Container(
                    margin: EdgeInsets.symmetric(vertical: 4),
                    height: prevH,
                    alignment: Alignment.center,
                    child: item != null
                        ? ItemPreview(item: item, size: prevS)
                        : Text('🪙', style: TextStyle(fontSize: coinF)),
                  ),
                  Text(faNum(r.coins),
                      style: TextStyle(
                          fontSize: amtF,
                          fontWeight: FontWeight.w900,
                          color: GameColors.gold)),
                  if (r.item != null)
                    Text(s('dayItem'),
                        style: TextStyle(
                            fontSize: itemF, color: Color(0xFFC4B5FD))),
                ],
              ),
              if (done)
                PositionedDirectional(
                  top: 0,
                  end: 2,
                  child: Text('✓',
                      style: TextStyle(
                          color: Color(0xFF7BE0A8),
                          fontWeight: FontWeight.bold)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final rewards = _status?.rewards ?? widget.fallbackRewards ?? <DailyReward>[];
    final available = _status?.available ?? false;
    if (rewards.isEmpty) {
      // Fixed height = loaded grid height, so the panel never jumps
      // between the spinner state and the loaded state.
      return AnimatedSize(
        duration: Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        child: SizedBox(
          height: (MediaQuery.sizeOf(context).height * 0.32).clamp(200.0, 289.0),
          child: Center(child: GameSpinner()),
        ),
      );
    }
    final rows = <Widget>[];
    var i = 0;
    while (i < rewards.length) {
      final rowCells = <Widget>[];
      var cols = 0;
      while (i < rewards.length && cols < 4) {
        final span = i == 6 ? 2 : 1;
        if (cols + span > 4) break;
        if (rowCells.isNotEmpty) rowCells.add(SizedBox(width: 8));
        rowCells.add(_cell(i, rewards[i], span: span));
        cols += span;
        i++;
      }
      // Rebuild with spacers between cells: _cell returns Expanded, so
      // insert spacers by rebuilding the row list in order.
      rows.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rowCells,
        ),
      ));
      if (i < rewards.length) rows.add(SizedBox(height: 8));
    }
    return AnimatedSize(
      duration: Duration(milliseconds: 220),
      curve: Curves.easeInOut,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in rows) r,
          SizedBox(height: 16),
          GameButton.gold(
            expand: true,
            onPressed: (available && !_busy) ? _claim : null,
            child: Text(available ? s('claim') : s('claimed')),
          ),
        ],
      ),
    );
  }
}

/// Rules modal (web RulesModal on master): wide popup titled
/// «آموزش بازی حکم», body = fa `rulesBody` verbatim (src/lib/i18n.tsx),
/// text-sm/leading-7/white-85 with 10px paragraph gaps.
Future<void> showRulesDialog(BuildContext context) {
  final paragraphs = [
    s('rule_p1'),
    s('rule_p2'),
    s('rule_p3'),
    s('rule_p4'),
    s('rule_p5'),
    s('rule_p6'),
  ];
  return showGameModal<void>(
    context,
    title: s('rulesTitle'),
    wide: true,
    // No inner scroll view: showGameModal wraps the child in a
    // shrinkWrap list that scrolls when the panel cap binds.
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in paragraphs) ...[
          Text(p,
              style: TextStyle(
                  fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                      .clamp(12.0, 14.0),
                  height: 2.0,
                  color: Color(0xD9FFFFFF))),
          SizedBox(height: 10),
        ],
      ],
    ),
  );
}

/// Leave confirmation (web LeaveConfirm): no close X, gold/red buttons.
Future<bool> showLeaveConfirm(
  BuildContext context, {
  required bool online,
}) {
  return showGameModal<bool>(
    context,
    barrierDismissible: false,
    showClose: false,
    // Builder: handlers must use the modal route's own context
    // so safePop can tell when the dialog is already closing
    // (a double-tap would otherwise pop the page underneath).
    child: StatefulBuilder(
      builder: (ctx, setDlgState) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            online
                ? s('leave_hand_warn')
                : s('leave_offline_warn'),
            style: TextStyle(
                fontSize: (MediaQuery.sizeOf(ctx).width * 0.036)
                    .clamp(12.0, 14.0),
                height: 1.8,
                color: Colors.white),
          ),
          SizedBox(height: 16),
          // In-match sound toggles (device request): same prefs
          // as Settings, applied live via GameAudio.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(s('sound_label'),
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(ctx).width * 0.036)
                          .clamp(12.0, 14.0),
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              ToggleSwitch(
                  value: GameAudio.sfxOn,
                  onChanged: (v) {
                    GameAudio.setSfx(v);
                    setDlgState(() {});
                  }),
            ],
          ),
          SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(s('music'),
                  style: TextStyle(
                      fontSize: (MediaQuery.sizeOf(ctx).width * 0.036)
                          .clamp(12.0, 14.0),
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              ToggleSwitch(
                  value: GameAudio.musicOn,
                  onChanged: (v) {
                    GameAudio.setMusic(v);
                    setDlgState(() {});
                  }),
            ],
          ),
          SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: GameButton.gold(
                  onPressed: () => safePop(ctx, false),
                  child: Text(s('continuePlaying')),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: GameButton.red(
                  onPressed: () => safePop(ctx, true),
                  child: Text(s('leave_btn')),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  ).then((v) => v ?? false);
}
