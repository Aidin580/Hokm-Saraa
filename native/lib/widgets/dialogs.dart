import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import 'game_cards.dart';
import 'ui_kit.dart';

/// Daily 7-day reward modal (web DailyModal): wide modal, 4-col grid,
/// day 7 spans 2, current day gold ring, check on done cells.
Future<bool?> showDailyDialog(BuildContext context, ApiClient api,
    {List<DailyReward>? fallbackRewards}) async {
  return showGameModal<bool>(
    context,
    title: 'جایزه روزانه',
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
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _claim() async {
    setState(() => _busy = true);
    try {
      await widget.api.claimDaily();
      GameAudio.coin();
      toastOk('دریافت شد!');
      final status = await widget.api.dailyStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _busy = false;
      });
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toastErr(errorFa(e.code));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
    }
  }

  Widget _cell(int i, DailyReward r, {int span = 1}) {
    final st = _status;
    final done = st != null &&
        (i < st.stage || (!st.available && i == st.stage - 1));
    final cur = st != null && st.available && i == st.stage;
    final item = r.item == null ? null : shopItemById[r.item!];
    return Expanded(
      flex: span,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: cur ? const Color(0x40ECBF62) : const Color(0x4D000000),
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
                  Text('روز ${faNum(i + 1)}',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xB3FFFFFF))),
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    height: 36,
                    alignment: Alignment.center,
                    child: item != null
                        ? ItemPreview(item: item, size: 34)
                        : const Text('🪙', style: TextStyle(fontSize: 24)),
                  ),
                  Text(faNum(r.coins),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: GameColors.gold)),
                  if (r.item != null)
                    const Text('+ قاب ویژه',
                        style: TextStyle(
                            fontSize: 10, color: Color(0xFFC4B5FD))),
                ],
              ),
              if (done)
                const PositionedDirectional(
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
    final rewards = _status?.rewards ?? widget.fallbackRewards ?? const <DailyReward>[];
    final available = _status?.available ?? false;
    if (rewards.isEmpty) {
      // Fixed height = loaded grid height, so the panel never jumps
      // between the spinner state and the loaded state.
      return const AnimatedSize(
        duration: Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        child: SizedBox(
          height: 289,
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
        if (rowCells.isNotEmpty) rowCells.add(const SizedBox(width: 8));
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
      if (i < rewards.length) rows.add(const SizedBox(height: 8));
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInOut,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in rows) r,
          const SizedBox(height: 16),
          GameButton.gold(
            expand: true,
            onPressed: (available && !_busy) ? _claim : null,
            child: Text(available ? 'دریافت' : 'دریافت شد!'),
          ),
        ],
      ),
    );
  }
}

/// Rules modal (web RulesModal): wide, paragraphs from rulesBody.
Future<void> showRulesDialog(BuildContext context) {
  const paragraphs = [
    'حاکم کسی است که پس از برداشت پنج برگ اول، یک خال را به‌عنوان حکم انتخاب می‌کند و بقیه‌ی بازیکنان موظف‌اند از او پیروی کنند.',
    'هر دست، بازیکنان به‌نوبت یک برگ بازی می‌کنند. بازیکنی که خالِ شروع‌شده را ندارد می‌تواند برگ حکم یا خال دیگری بیندازد.',
    'برگ حکم از همه‌ی خال‌های دیگر بالاتر است؛ در میان برگ‌های هم‌خال، بالاترین عدد برنده می‌شود.',
    'تیمی که در هر دست هفت پیچ (تریک) یا بیشتر بگیرد، آن دست را می‌برد و امتیاز آن را کسب می‌کند.',
    'هدف، رسیدن به امتیاز لازم (مثلاً ۳ دست از ۵) پیش از تیم حریف است. تیم حاکم اگر دست را ببازد، امتیاز دوبرابر به حریف می‌رسد.',
    'ورق آس حکم بالاترین برگ کل بازی است و شاه حکم درست زیر آن قرار می‌گیرد.',
  ];
  return showGameModal<void>(
    context,
    title: 'آموزش بازی حکم',
    wide: true,
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in paragraphs) ...[
            Text(p,
                style: const TextStyle(
                    fontSize: 14, height: 1.95, color: Color(0xD9FFFFFF))),
            const SizedBox(height: 10),
          ],
        ],
      ),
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
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          online
              ? 'با خروج از بازی، این دست را واگذار می‌کنید و بازی برای شما تمام می‌شود.'
              : 'با خروج از بازی آفلاین، پیشرفت این بازی از دست می‌رود.',
          style: const TextStyle(fontSize: 14, height: 1.8, color: Colors.white),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: GameButton.gold(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('ادامه بازی'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GameButton.red(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('خروج'),
              ),
            ),
          ],
        ),
      ],
    ),
  ).then((v) => v ?? false);
}
