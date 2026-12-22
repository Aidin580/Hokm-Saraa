import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';

/// Guest onboarding + account login, mirroring web Onboarding
/// (Boot.tsx): username availability check (debounced 350ms), free
/// avatar choice, guest creation, account login.
class OnboardingScreen extends StatefulWidget {
  final ApiClient api;
  final void Function(Me me) onDone;

  const OnboardingScreen({super.key, required this.api, required this.onDone});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _nameCtrl = NoComposingUnderlineController();
  final _emailCtrl = NoComposingUnderlineController();
  final _pwCtrl = NoComposingUnderlineController();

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
    if (created != null) {
      GameAudio.coin();
      widget.onDone(created);
    } else {
      GameAudio.error();
    }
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

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Color(0xCCFFFFFF))),
      );

  Widget _statusLine() {
    Widget content = const SizedBox(height: 20);
    if (_nameState == 'checking') {
      content = const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('…', style: TextStyle(color: Color(0x80FFFFFF))),
      );
    } else if (_nameState == 'ok') {
      content = const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('✓ قابل استفاده',
            style: TextStyle(fontSize: 12, color: Color(0xFF7BE0A8))),
      );
    } else if (_nameState != 'idle') {
      content = Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('✗ ${errorFa(_nameState)}',
            style: const TextStyle(fontSize: 12, color: Color(0xFFFF8F86))),
      );
    }
    return SizedBox(height: 20, child: content);
  }

  @override
  Widget build(BuildContext context) {
    final freeAvatars =
        catalog.where((i) => i.free && i.type == 'avatar').toList();
    return GameBackground(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 448),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Image.asset(
                        'assets/art/logo.webp',
                        width: 120,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                      const SizedBox.shrink(),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (!_loginMode)
                    SlideUpIn(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: panelDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _label('نام کاربری خود را انتخاب کنید'),
                            TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                              controller: _nameCtrl,
                              maxLength: 16,
                              enableSuggestions: false,
                              autocorrect: false,
                              onChanged: _onNameChanged,
                              decoration: gameInputDecoration('نام کاربری',
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 12)),
                              style: const TextStyle(fontSize: 18),
                            ),
                            const SizedBox(height: 4),
                            _statusLine(),
                            const SizedBox(height: 12),
                            _label('آواتار خود را انتخاب کنید'),
                            Row(
                              children: [
                                for (final a in freeAvatars) ...[
                                  Expanded(child: _avatarCard(a)),
                                  if (a != freeAvatars.last)
                                    const SizedBox(width: 12),
                                ],
                              ],
                            ),
                            const SizedBox(height: 20),
                            const Text(
                              'یک حساب مهمان روی این دستگاه ساخته می‌شود. برای حفظ پیشرفت هنگام تعویض گوشی، در تنظیمات حساب ایمیلی را متصل کنید؛ بدون اتصال، با گم‌شدن دستگاه امکان بازیابی وجود ندارد.',
                              style: TextStyle(
                                  fontSize: 12,
                                  height: 1.7,
                                  color: Color(0x8CFFFFFF)),
                            ),
                            const SizedBox(height: 12),
                            if (_msg.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(_msg,
                                    style: const TextStyle(
                                        fontSize: 14,
                                        color: Color(0xFFFF8F86))),
                              ),
                            GameButton.gold(
                              expand: true,
                              fontSize: 18,
                              onPressed:
                                  (_nameState == 'ok' && !_busy) ? _submitGuest : null,
                              child: _busy
                                  ? const GameSpinner(size: 22)
                                  : const Text('شروع بازی'),
                            ),
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _loginMode = true),
                              child: const Text('قبلاً حساب دارم',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: Color(0x99FFFFFF),
                                      decoration: TextDecoration.underline)),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SlideUpIn(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: panelDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                                controller: _emailCtrl,
                                enableSuggestions: false,
                                autocorrect: false,
                                keyboardType: TextInputType.emailAddress,
                                decoration: gameInputDecoration('ایمیل'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                                controller: _pwCtrl,
                                enableSuggestions: false,
                                autocorrect: false,
                                obscureText: true,
                                decoration:
                                    gameInputDecoration('گذرواژه (حداقل ۸ نویسه)'),
                              ),
                            ),
                            if (_msg.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(_msg,
                                  style: const TextStyle(
                                      fontSize: 14,
                                      color: Color(0xFFFF8F86))),
                            ],
                            const SizedBox(height: 16),
                            GameButton.gold(
                              expand: true,
                              onPressed: _busy ? null : _submitLogin,
                              child: _busy
                                  ? const GameSpinner(size: 22)
                                  : const Text('ورود'),
                            ),
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: () => setState(() {
                                _loginMode = false;
                                _msg = '';
                              }),
                              child: const Text('بازگشت',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: Color(0x99FFFFFF),
                                      decoration: TextDecoration.underline)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _avatarCard(ShopItem a) {
    final selected = _avatar == a.id;
    return GestureDetector(
      onTap: () {
        GameAudio.click();
        setState(() => _avatar = a.id);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xB35A341D) : const Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? GameColors.gold
                : const Color(0x40B8893F),
            width: 2,
          ),
          boxShadow: selected
              ? const [
                  BoxShadow(
                      color: Color(0xFF160B05),
                      blurRadius: 0,
                      offset: Offset(0, 4)),
                ]
              : null,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(
              opacity: selected ? 1 : 0.7,
              child: Column(
                children: [
                  AvatarWidget(avatar: a.id, frame: 'fr_basic', size: 84),
                  const SizedBox(height: 20),
                  Text(a.fa,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            if (selected)
              PositionedDirectional(
                top: -4,
                end: 4,
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: GameColors.gold,
                    shape: BoxShape.circle,
                  ),
                  child: const Text('✓',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF2A1D00))),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
