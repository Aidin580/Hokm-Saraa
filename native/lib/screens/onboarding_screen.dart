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
import '../core/strings.dart';

/// Guest onboarding + account login, mirroring web Onboarding
/// (Boot.tsx): username availability check (debounced 350ms), free
/// avatar choice, guest creation, account login.
class OnboardingScreen extends StatefulWidget {
  final ApiClient api;
  final void Function(Me me) onDone;

  OnboardingScreen({super.key, required this.api, required this.onDone});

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
    _debounce = Timer(Duration(milliseconds: 350), () async {
      try {
        final available = await widget.api.checkUsername(name);
        if (!mounted || my != _seq) return;
        setState(() => _nameState = available ? 'ok' : 'name_taken');
      } on ApiException catch (e) {
        if (!mounted || my != _seq) return;
        setState(() => _nameState = e.code);
      } catch (_) {
        if (!mounted || my != _seq) return;
        // Network failure must be VISIBLE (and recoverable), not a
        // silent idle that leaves the start button dead-grey.
        setState(() => _nameState = 'network');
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
      setState(() => _msg = s('bad_email'));
      return;
    }
    if (pw.length < 8) {
      setState(() => _msg = s('weak_password'));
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
        padding: EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: TextStyle(
                fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                    .clamp(12.0, 14.0),
                fontWeight: FontWeight.bold,
                color: Color(0xCCFFFFFF))),
      );

  Widget _statusLine() {
    Widget content = SizedBox(height: 20);
    if (_nameState == 'checking') {
      content = Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('…', style: TextStyle(color: Color(0x80FFFFFF))),
      );
    } else if (_nameState == 'ok') {
      content = Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(s('usable_mark'),
            style: TextStyle(fontSize: (MediaQuery.sizeOf(context).width * 0.031).clamp(10.5, 12.0), color: Color(0xFF7BE0A8))),
      );
    } else if (_nameState == 'idle' &&
        _nameCtrl.text.trim().isNotEmpty &&
        _nameCtrl.text.trim().length < 3) {
      content = Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(s('name_min3'),
            style: TextStyle(fontSize: (MediaQuery.sizeOf(context).width * 0.031).clamp(10.5, 12.0), color: Color(0x80FFFFFF))),
      );
    } else if (_nameState != 'idle') {
      content = Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text('✗ ${errorFa(_nameState)}',
            style: TextStyle(fontSize: (MediaQuery.sizeOf(context).width * 0.031).clamp(10.5, 12.0), color: Color(0xFFFF8F86))),
      );
    }
    return SizedBox(height: 20, child: content);
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final smallF = (sheetW * 0.031).clamp(10.5, 12.0);
    final inputF = (sheetW * 0.046).clamp(15.0, 18.0);
    final logoW = (sheetW * 0.308).clamp(96.0, 120.0);
    final freeAvatars =
        catalog.where((i) => i.free && i.type == 'avatar').toList();
    return GameBackground(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 448),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Image.asset(
                        'assets/art/logo.webp',
                        width: logoW,
                        cacheWidth:
                            (logoW * MediaQuery.of(context).devicePixelRatio)
                                .round(),
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, __, ___) => SizedBox.shrink(),
                      ),
                      SizedBox.shrink(),
                    ],
                  ),
                  SizedBox(height: 20),
                  if (!_loginMode)
                    SlideUpIn(
                      child: Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
                        decoration: panelDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _label(s('chooseName')),
                            TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                              controller: _nameCtrl,
                              maxLength: 16,
                              enableSuggestions: false,
                              autocorrect: false,
                              onChanged: _onNameChanged,
                              decoration: gameInputDecoration(s('username'),
                                  padding: EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 12)),
                              style: TextStyle(fontSize: inputF),
                            ),
                            SizedBox(height: 4),
                            _statusLine(),
                            SizedBox(height: 12),
                            _label(s('chooseAvatar')),
                            Row(
                              children: [
                                for (final a in freeAvatars) ...[
                                  Expanded(child: _avatarCard(a)),
                                  if (a != freeAvatars.last)
                                    SizedBox(width: 12),
                                ],
                              ],
                            ),
                            SizedBox(height: 20),
                            Text(
                              s('guestNote'),
                              style: TextStyle(
                                  fontSize: smallF,
                                  height: 1.7,
                                  color: Color(0x8CFFFFFF)),
                            ),
                            SizedBox(height: 12),
                            if (_msg.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(bottom: 12),
                                child: Text(_msg,
                                    style: TextStyle(
                                        fontSize: bodyF,
                                        color: Color(0xFFFF8F86))),
                              ),
                            GameButton.gold(
                              expand: true,
                              fontSize: inputF,
                              onPressed:
                                  ((_nameState == 'ok' || _nameState == 'network') &&
                                      !_busy)
                                      ? _submitGuest
                                      : null,
                              child: _busy
                                  ? GameSpinner(size: inputF + 4)
                                  : Text(s('start')),
                            ),
                            SizedBox(height: 12),
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _loginMode = true),
                              child: Text(s('loginExisting'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: bodyF,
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
                        padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.051)
                .clamp(14.0, 20.0)),
                        decoration: panelDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                                controller: _emailCtrl,
                                enableSuggestions: false,
                                autocorrect: false,
                                keyboardType: TextInputType.emailAddress,
                                decoration: gameInputDecoration(s('email')),
                              ),
                            ),
                            SizedBox(height: 12),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                                controller: _pwCtrl,
                                enableSuggestions: false,
                                autocorrect: false,
                                obscureText: true,
                                decoration:
                                    gameInputDecoration(s('password')),
                              ),
                            ),
                            if (_msg.isNotEmpty) ...[
                              SizedBox(height: 12),
                              Text(_msg,
                                  style: TextStyle(
                                      fontSize: bodyF,
                                      color: Color(0xFFFF8F86))),
                            ],
                            SizedBox(height: 16),
                            GameButton.gold(
                              expand: true,
                              onPressed: _busy ? null : _submitLogin,
                              child: _busy
                                  ? GameSpinner(size: inputF + 4)
                                  : Text(s('login')),
                            ),
                            SizedBox(height: 12),
                            GestureDetector(
                              onTap: () => setState(() {
                                _loginMode = false;
                                _msg = '';
                              }),
                              child: Text(s('back'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: bodyF,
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
    // Continuous avatar size tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final avS = (sheetW * 0.185).clamp(54.0, 72.0);
    final nameF = (sheetW * 0.036).clamp(12.0, 14.0);
    final badgeS = avS * 0.33;
    final selected = _avatar == a.id;
    return GestureDetector(
      onTap: () {
        GameAudio.click();
        setState(() => _avatar = a.id);
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? Color(0xB35A341D) : Color(0x40000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? GameColors.gold
                : Color(0x40B8893F),
            width: 2,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                      color: Color(0xFF160B05),
                      blurRadius: 0,
                      offset: Offset(0, 4)),
                ]
              : null,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          // Center the portrait+label in the card (the default
          // topStart alignment pinned them to the RTL start edge).
          alignment: Alignment.topCenter,
          children: [
            Opacity(
              opacity: selected ? 1 : 0.7,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AvatarWidget(avatar: a.id, frame: 'fr_basic', size: avS),
                  SizedBox(height: 16),
                  Text(a.name,
                      style: TextStyle(
                          fontSize: nameF, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            if (selected)
              PositionedDirectional(
                top: -4,
                end: 4,
                child: Container(
                  width: badgeS,
                  height: badgeS,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: GameColors.gold,
                    shape: BoxShape.circle,
                  ),
                  child: Text('✓',
                      style: TextStyle(
                          fontSize: badgeS * 0.5,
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
