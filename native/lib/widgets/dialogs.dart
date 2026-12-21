import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/avatar_catalog.dart';
import '../core/models.dart';
import '../core/theme.dart';

/// Daily 7-day reward modal, mirroring web DailyModal.
/// Returns true when a reward was claimed (caller refreshes profile).
Future<bool?> showDailyDialog(BuildContext context, ApiClient api,
    {List<DailyReward>? fallbackRewards}) async {
  return showDialog<bool>(
    context: context,
    builder: (_) =>
        _DailyDialog(api: api, fallbackRewards: fallbackRewards),
  );
}

class _DailyDialog extends StatefulWidget {
  final ApiClient api;
  final List<DailyReward>? fallbackRewards;
  const _DailyDialog({required this.api, this.fallbackRewards});

  @override
  State<_DailyDialog> createState() => _DailyDialogState();
}

class _DailyDialogState extends State<_DailyDialog> {
  DailyStatus? _status;
  bool _busy = false;
  bool _claimed = false;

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
      if (!mounted) return;
      setState(() {
        _claimed = true;
        _busy = false;
      });
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('دریافت شد!')));
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(errorFa(e.code))));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
    }
  }

  Widget _dayCell(int i, DailyReward r, {int flex = 1}) {
    final st = _status;
    final done = st != null &&
        (i < st.stage || (!st.available && i == st.stage - 1));
    final cur = st != null && st.available && i == st.stage;

    final itemAsset = r.item == null ? null : frameAsset(r.item!);
    return Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: cur
              ? const Color(0x40ECBF62)
              : const Color(0x4D000000),
          borderRadius: BorderRadius.circular(16),
          border: cur
              ? Border.all(color: GameColors.gold, width: 2)
              : null,
        ),
        child: Opacity(
          opacity: done ? 0.55 : 1,
          child: Stack(
            children: [
              Column(
                children: [
                  Text(
                    'روز ${faNum(i + 1)}',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 36,
                    child: itemAsset != null
                        ? Image.asset(itemAsset,
                            errorBuilder: (_, __, ___) =>
                                const Text('🎁', style: TextStyle(fontSize: 24)))
                        : const Text('🪙', style: TextStyle(fontSize: 24)),
                  ),
                  Text(
                    faNum(r.coins),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: GameColors.gold),
                  ),
                  if (r.item != null)
                    const Text(
                      '+ قاب ویژه',
                      style:
                          TextStyle(fontSize: 10, color: Color(0xFFC4B5FD)),
                    ),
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
    final rewards = _status?.rewards ?? widget.fallbackRewards ?? const [];
    final available = _status?.available ?? false;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        decoration: panelDecoration(),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'جایزه روزانه',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: GameColors.gold),
            ),
            const SizedBox(height: 16),
            if (_status == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: CircularProgressIndicator(color: GameColors.gold),
                ),
              )
            else ...[
              Row(
                children: [
                  for (var i = 0; i < 4 && i < rewards.length; i++) ...[
                    _dayCell(i, rewards[i]),
                    if (i < 3) const SizedBox(width: 8),
                  ],
                ],
              ),
              if (rewards.length > 4) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    _dayCell(4, rewards[4]),
                    const SizedBox(width: 8),
                    _dayCell(5, rewards[5]),
                    const SizedBox(width: 8),
                    _dayCell(6, rewards[6], flex: 2),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: (!available || _busy || _claimed) ? null : _claim,
                style: FilledButton.styleFrom(
                  backgroundColor: GameColors.gold,
                  foregroundColor: const Color(0xFF2A1D00),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  textStyle: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.5, color: Color(0xFF2A1D00)),
                      )
                    : Text(available ? 'دریافت' : 'امروز دریافت کرده‌اید'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rules of Hokm — short Persian summary shown from the home "?" button.
Future<void> showRulesDialog(BuildContext context) {
  const rules = [
    ('حکم گرفتن', 'حاکم (توزیع‌کننده) پس از گرفتن ۵ برگ، یکی از خال‌ها را به‌عنوان حکم انتخاب می‌کند.'),
    ('هدف', 'تیم شما باید زودتر از تیم حریف به امتیاز لازم برسد؛ هر دست، تیم برنده‌اش مشخص می‌شود.'),
    ('دنبال کردن خال', 'باید از خالِ سرباز شروع‌شده بازی کنید؛ اگر ندارید، می‌توانید برگ حکم یا خال دیگری بیندازید.'),
    ('برنده دست', 'برگ حکم از همه خال‌ها بالاتر است؛ بین برگ‌های هم‌خال، بالاترین عدد برنده می‌شود.'),
    ('وزیر و شاه', 'وزیر (بی‌بی) حکم بالاترین برگ حکم است و شاه زیر آن قرار می‌گیرد.'),
  ];
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        decoration: panelDecoration(),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'قوانین',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: GameColors.gold),
            ),
            const SizedBox(height: 14),
            for (final (title, body) in rules) ...[
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: GameColors.gold)),
              const SizedBox(height: 2),
              Text(body,
                  style: const TextStyle(
                      color: Colors.white70, height: 1.7, fontSize: 13)),
              const SizedBox(height: 10),
            ],
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: GameColors.gold,
                foregroundColor: const Color(0xFF2A1D00),
              ),
              child: const Text('باشه'),
            ),
          ],
        ),
      ),
    ),
  );
}
