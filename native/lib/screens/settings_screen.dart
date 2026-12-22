import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';
import 'onboarding_screen.dart';

const _notifCats = [
  'friend_request',
  'friend_online',
  'invite',
  'result',
  'leaderboard',
  'announcement',
];

const _catLabels = <String, String>{
  'friend_request': 'درخواست دوستی',
  'friend_online': 'آنلاین‌شدن دوستان',
  'invite': 'دعوت به بازی',
  'result': 'نتیجه و جایزه بازی',
  'leaderboard': 'جایزه رتبه‌بندی',
  'announcement': 'اطلاعیه‌ها',
};

/// Settings (web Settings.tsx): language, sound/music/volume, online-only
/// notification prefs and account panel (rename, link e-mail, logout).
class SettingsScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final bool online;
  final ValueChanged<Me> onMeChanged;
  final VoidCallback? onLoggedOut;

  const SettingsScreen({
    super.key,
    required this.api,
    required this.me,
    required this.online,
    required this.onMeChanged,
    this.onLoggedOut,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Me _me;
  bool _sfx = true;
  bool _music = true;
  double _volume = 0.7;
  final _nameCtrl = NoComposingUnderlineController();
  final _emailCtrl = NoComposingUnderlineController();
  final _pwCtrl = NoComposingUnderlineController();

  @override
  void initState() {
    super.initState();
    _me = widget.me;
    _sfx = GameAudio.sfxOn;
    _music = GameAudio.musicOn;
    _volume = GameAudio.volume;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  void _upd({bool? sfx, bool? music, double? volume}) {
    setState(() {
      if (sfx != null) _sfx = sfx;
      if (music != null) _music = music;
      if (volume != null) _volume = volume;
    });
    if (sfx != null) GameAudio.setSfx(sfx);
    if (music != null) GameAudio.setMusic(music);
    if (volume != null) GameAudio.setVolume(volume);
  }

  Future<void> _refreshMe() async {
    try {
      final r = await widget.api.fetchMe();
      if (!mounted) return;
      setState(() => _me = r.me);
      widget.onMeChanged(r.me);
    } catch (_) {}
  }

  Future<void> _toggleNotif(String cat, bool v) async {
    // Optimistic local flip so the switch responds instantly (web
    // waits for refresh; visually equivalent after PATCH resolves).
    final updated = Map<String, bool>.from(_me.notifPrefs)..[cat] = v;
    setState(() => _me = _me.copyWith(notifPrefs: updated));
    try {
      await widget.api.patchMe({
        'notifPrefs': {cat: v},
      });
      await _refreshMe();
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
      await _refreshMe();
    } catch (_) {
      await _refreshMe();
    }
  }

  Future<void> _changeName() async {
    try {
      await widget.api.changeUsername(_nameCtrl.text.trim());
      _nameCtrl.clear();
      toastOk('ذخیره شد');
      await _refreshMe();
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
    } catch (_) {
      toastErr(errorFa('network'));
    }
  }

  Future<void> _link() async {
    try {
      await widget.api.linkAccount(_emailCtrl.text.trim(), _pwCtrl.text);
      toastOk('حساب متصل شد');
      await _refreshMe();
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
    } catch (_) {
      toastErr(errorFa('network'));
    }
  }

  Future<void> _logout() async {
    try {
      await widget.api.logout();
    } catch (_) {}
    if (!mounted) return;
    if (widget.onLoggedOut != null) {
      widget.onLoggedOut!.call();
      return;
    }
    // Fallback: show onboarding (host usually handles session reset).
    final navigator = Navigator.of(context);
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => OnboardingScreen(
          api: widget.api,
          onDone: (_) {},
        ),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: 'تنظیمات',
          onBack: () => Navigator.of(context).pop(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _section(
                title: 'زبان',
                child: Segmented<String>(
                  value: 'fa',
                  options: const [
                    ('fa', 'پارسی'),
                    ('en', 'English'),
                  ],
                  onChange: (v) {
                    if (widget.online) {
                      widget.api.patchMe({'lang': v}).catchError((_) => {});
                    }
                    toastAd('نسخه انگلیسی به‌زودی');
                  },
                ),
              ),
              const SizedBox(height: 16),
              _section(
                child: Column(
                  children: [
                    _toggleRow('صدا', _sfx, (v) => _upd(sfx: v)),
                    const SizedBox(height: 12),
                    _toggleRow('موسیقی', _music, (v) => _upd(music: v)),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: const Text('بلندی صدا',
                          style: TextStyle(
                              fontSize: 12, color: Color(0x99FFFFFF))),
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: const Color(0xFFE8C767),
                        thumbColor: const Color(0xFFE8C767),
                        inactiveTrackColor: const Color(0x33FFFFFF),
                      ),
                      child: Slider(
                        value: _volume,
                        min: 0,
                        max: 1,
                        divisions: 20,
                        onChanged: (v) => _upd(volume: v),
                        onChangeEnd: (_) => GameAudio.playCard(),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.online) ...[
                const SizedBox(height: 16),
                _section(
                  title: 'اعلان‌ها',
                  child: Column(
                    children: [
                      for (final c in _notifCats)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: _toggleRow(
                            _catLabels[c] ?? c,
                            _me.notifPrefs[c] != false,
                            (v) => _toggleNotif(c, v),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _accountSection(),
              ],
              const SizedBox(height: 16),
              Text('نسخه $appVersion · ${faNum(_me.level)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12, color: Color(0x66FFFFFF))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section({String? title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: GameColors.gold)),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
  }

  Widget _toggleRow(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.bold)),
        ToggleSwitch(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _accountSection() {
    final free = _me.nameChangeFree;
    final statusText = free
        ? '✓ تغییر رایگان در دسترس است'
        : 'هزینه: ${faNum(_me.nameChangeCost)} سکه'
            '${_me.nameChangeNextFreeAt != null ? ' · تغییر رایگان بعدی: ${faDateTime(parseServerDate(_me.nameChangeNextFreeAt) ?? DateTime.now().toUtc())}' : ''}';
    final canChange = _nameCtrl.text.trim().length >= 3;
    return _section(
      title: 'حساب کاربری',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: CopyIdChip(id: _me.publicId),
          ),
          const SizedBox(height: 12),
          Text(statusText,
              style: const TextStyle(
                  fontSize: 12, color: Color(0x99FFFFFF))),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                  controller: _nameCtrl,
                  maxLength: 16,
                  enableSuggestions: false,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: gameInputDecoration(_me.username,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10)),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              GameButton.gold(
                onPressed: canChange ? _changeName : null,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                minHeight: 0,
                fontSize: 14,
                child: const Text('تغییر نام'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_me.linked)
            Text('✓ حساب شما متصل است (${_me.email})',
                style: const TextStyle(
                    fontSize: 14, color: Color(0xFF7BE0A8)))
          else ...[
            Container(
              padding: const EdgeInsets.only(top: 12),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: Color(0x1AFFFFFF)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('اتصال حساب ایمیل',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text(
                    'با خروج یا تعویض گوشی، پیشرفت حسابی که فقط مهمان است قابل بازیابی نیست؛ ایمیل را متصل کنید تا حسابتان امن بماند.',
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.7,
                        color: Color(0x8CFFFFFF)),
                  ),
                  const SizedBox(height: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                      controller: _emailCtrl,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.emailAddress,
                      decoration: gameInputDecoration('ایمیل',
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(spellCheckConfiguration: const SpellCheckConfiguration.disabled(), 
                      controller: _pwCtrl,
                      enableSuggestions: false,
                      autocorrect: false,
                      obscureText: true,
                      decoration: gameInputDecoration(
                          'گذرواژه (حداقل ۸ نویسه)',
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  GameButton.green(
                    expand: true,
                    fontSize: 14,
                    onPressed: _link,
                    child: const Text('اتصال حساب ایمیل'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          GameButton.ghost(
            expand: true,
            fontSize: 14,
            onPressed: _logout,
            child: const Text('خروج از حساب'),
          ),
        ],
      ),
    );
  }
}
