import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/avatar_catalog.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';

/// Guest onboarding + account login, mirroring web Onboarding
/// (src/components/screens/Boot.tsx): username availability check
/// (debounced 350ms), free avatar choice, guest creation, account login.
class OnboardingScreen extends StatefulWidget {
  final ApiClient api;
  final void Function(Me me) onDone;

  const OnboardingScreen({super.key, required this.api, required this.onDone});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _pwCtrl = TextEditingController();

  String _nameState = 'idle'; // idle | checking | ok | <error code>
  String _avatar = 'av_cyrus';
  bool _busy = false;
  bool _loginMode = false;
  String _msg = '';

  Timer? _debounce;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  void _onNameChanged(String value) {
    final name = value.trim();
    _debounce?.cancel();
    if (name.length < 3) {
      setState(() => _nameState = 'idle');
      return;
    }
    final my = ++_seq;
    setState(() => _nameState = 'checking');
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final available = await widget.api.checkUsername(name);
        if (!mounted || my != _seq) return;
        setState(() => _nameState = available ? 'ok' : 'name_taken');
      } on ApiException catch (e) {
        if (!mounted || my != _seq) return;
        setState(() => _nameState = e.code);
      } catch (_) {
        if (!mounted || my != _seq) return;
        setState(() => _nameState = 'idle');
      }
    });
  }

  Future<void> _submitGuest() async {
    setState(() {
      _busy = true;
      _msg = '';
    });
    // Navigation (onDone) runs *outside* the try: if anything in the
    // transition threw, it must not be misreported as a failed guest
    // creation — the account/token are already saved by then.
    Me? created;
    String? error;
    try {
      final (_, me) =
          await widget.api.createGuest(_nameCtrl.text.trim(), _avatar);
      created = me;
    } on ApiException catch (e) {
      error = errorFa(e.code);
    } catch (_) {
      error = errorFa('network');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = error ?? '';
    });
    if (created != null) widget.onDone(created);
  }

  Future<void> _submitLogin() async {
    final email = _emailCtrl.text.trim();
    final pw = _pwCtrl.text;
    if (!email.contains('@') || email.length < 5) {
      setState(() => _msg = 'ایمیل نامعتبر');
      return;
    }
    if (pw.length < 8) {
      setState(() => _msg = 'گذرواژه کوتاه است');
      return;
    }
    setState(() {
      _busy = true;
      _msg = '';
    });
    Me? created;
    String? error;
    try {
      final (_, me) = await widget.api.login(email, pw);
      created = me;
    } on ApiException catch (e) {
      error = errorFa(e.code);
    } catch (_) {
      error = errorFa('network');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = error ?? '';
    });
    if (created != null) widget.onDone(created);
  }

  InputDecoration _fieldDecoration(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38),
        filled: true,
        fillColor: const Color(0x4D000000),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: GameColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: GameColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: GameColors.gold, width: 1.5),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      );

  @override
  Widget build(BuildContext context) {
    final ok = _nameState == 'ok';
    return GameBackground(
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Image.asset(
                    'assets/art/logo.webp',
                    width: 120,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                  TextButton(
                    onPressed: () => ScaffoldMessenger.of(context)
                      ..clearSnackBars()
                      ..showSnackBar(
                        const SnackBar(
                            content: Text('نسخه بومی فعلاً فارسی است')),
                      ),
                    child: const Text('English'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                decoration: panelDecoration(),
                padding: const EdgeInsets.all(20),
                child: _loginMode ? _buildLogin() : _buildGuest(ok),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuest(bool ok) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'نام کاربری خود را انتخاب کنید',
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white70),
        ),
        const SizedBox(height: 8),
        TextField(
            enableSuggestions: false,
            autocorrect: false,
          controller: _nameCtrl,
          maxLength: 16,
          decoration: _fieldDecoration('نام کاربری'),
          style: const TextStyle(fontSize: 17),
          onChanged: _onNameChanged,
        ),
        SizedBox(
          height: 20,
          child: _nameState == 'checking'
              ? const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('…', style: TextStyle(color: Colors.white54)),
                )
              : _nameState == 'ok'
                  ? const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '✓ قابل استفاده',
                        style: TextStyle(color: Color(0xFF7BE0A8), fontSize: 12),
                      ),
                    )
                  : _nameState != 'idle'
                      ? Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            errorFa(_nameState),
                            style: const TextStyle(
                                color: Color(0xFFFF8F86), fontSize: 12),
                          ),
                        )
                      : null,
        ),
        const SizedBox(height: 12),
        const Text(
          'آواتار خود را انتخاب کنید',
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white70),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final a in freeAvatars) ...[
              Expanded(child: _avatarChoice(a)),
              if (a != freeAvatars.last) const SizedBox(width: 12),
            ],
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'یک حساب مهمان روی این دستگاه ساخته می‌شود. برای حفظ پیشرفت هنگام تعویض گوشی، '
          'در تنظیمات حساب ایمیلی را متصل کنید؛ بدون اتصال، با گم‌شدن دستگاه امکان بازیابی وجود ندارد.',
          style: TextStyle(fontSize: 12, height: 1.8, color: Colors.white54),
        ),
        if (_msg.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_msg,
              style: const TextStyle(color: Color(0xFFFF8F86), fontSize: 14)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: (!ok || _busy) ? null : _submitGuest,
          style: FilledButton.styleFrom(
            backgroundColor: GameColors.gold,
            foregroundColor: const Color(0xFF2A1D00),
            padding: const EdgeInsets.symmetric(vertical: 14),
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Color(0xFF2A1D00)),
                )
              : const Text('شروع بازی'),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => setState(() {
            _loginMode = true;
            _msg = '';
          }),
          child: const Text(
            'قبلاً حساب دارم',
            style: TextStyle(color: Colors.white60),
          ),
        ),
      ],
    );
  }

  Widget _avatarChoice(FreeAvatar a) {
    final selected = _avatar == a.id;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _avatar = a.id),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF5A341D) : const Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? GameColors.gold : const Color(0x40B8893F),
            width: 2,
          ),
        ),
        child: Stack(
          children: [
            Column(
              children: [
                AvatarWidget(avatar: a.id, frame: 'fr_basic', size: 84),
                const SizedBox(height: 8),
                Text(a.faName,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.bold)),
              ],
            ),
            if (selected)
              PositionedDirectional(
                top: 6,
                end: 6,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(
                    color: GameColors.gold,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '✓',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2A1D00)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogin() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'ورود به حساب',
          style: TextStyle(
              fontSize: 18, fontWeight: FontWeight.bold, color: GameColors.gold),
        ),
        const SizedBox(height: 16),
        TextField(
            enableSuggestions: false,
            autocorrect: false,
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: _fieldDecoration('ایمیل'),
        ),
        const SizedBox(height: 12),
        TextField(
            enableSuggestions: false,
            autocorrect: false,
          controller: _pwCtrl,
          obscureText: true,
          decoration: _fieldDecoration('گذرواژه (حداقل ۸ نویسه)'),
        ),
        if (_msg.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_msg,
              style: const TextStyle(color: Color(0xFFFF8F86), fontSize: 14)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _submitLogin,
          style: FilledButton.styleFrom(
            backgroundColor: GameColors.gold,
            foregroundColor: const Color(0xFF2A1D00),
            padding: const EdgeInsets.symmetric(vertical: 14),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Color(0xFF2A1D00)),
                )
              : const Text('ورود'),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => setState(() {
            _loginMode = false;
            _msg = '';
          }),
          child: const Text(
            'بازگشت به ساخت حساب مهمان',
            style: TextStyle(color: Colors.white60),
          ),
        ),
      ],
    );
  }
}
