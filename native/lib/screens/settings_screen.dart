import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../widgets/screen_scaffold.dart';

/// Settings (web Settings.tsx): language, sound/music/volume,
/// notification preferences, account (copy ID, rename, link e-mail,
/// logout).
class SettingsScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final ValueChanged<Me> onMeChanged;
  final VoidCallback onLoggedOut;

  const SettingsScreen({
    super.key,
    required this.api,
    required this.me,
    required this.onMeChanged,
    required this.onLoggedOut,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

const _notifCats = <(String, String)>[
  ('friend_request', 'درخواست دوستی'),
  ('friend_online', 'آنلاین شدن دوست'),
  ('invite', 'دعوت به بازی'),
  ('result', 'نتیجه بازی'),
  ('leaderboard', 'رتبه‌بندی'),
  ('announcement', 'اعلان‌ها'),
];

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _sfx;
  late bool _music;
  late double _volume;
  late String _lang;
  late Map<String, bool> _notif;

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _pwCtrl = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.api.prefs;
    _sfx = p.getBool('hs_sfx') ?? true;
    _music = p.getBool('hs_music') ?? true;
    _volume = p.getDouble('hs_volume') ?? 0.7;
    _lang = p.getString('hs_lang') ?? widget.me.lang;
    _notif = {
      for (final (k, _) in _notifCats) k: widget.me.notifPrefs[k] != false,
    };
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshMe() async {
    try {
      final r = await widget.api.fetchMe();
      widget.onMeChanged(r.me);
      if (mounted) {
        setState(() {
          _notif = {
            for (final (k, _) in _notifCats) k: r.me.notifPrefs[k] != false,
          };
          _lang = r.me.lang;
        });
      }
    } catch (_) {}
  }

  Widget _section(String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: GameColors.gold)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _row(String label, Widget trailing) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
              child: Text(label, style: const TextStyle(fontSize: 14))),
          trailing,
        ],
      ),
    );
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: const Color(0x4D000000),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      );

  Future<void> _changeName() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 3 || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.changeUsername(name);
      GameAudio.click();
      _nameCtrl.clear();
      if (!mounted) return;
      showGameToast(context, 'نام کاربری تغییر کرد');
      await _refreshMe();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _link() async {
    final email = _emailCtrl.text.trim();
    final pw = _pwCtrl.text;
    if (!email.contains('@') || email.length < 5) {
      showGameToast(context, 'ایمیل نامعتبر است');
      return;
    }
    if (pw.length < 8) {
      showGameToast(context, 'گذرواژه کوتاه است');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.linkAccount(email, pw);
      GameAudio.click();
      if (!mounted) return;
      showGameToast(context, 'حساب متصل شد');
      _pwCtrl.clear();
      await _refreshMe();
    } on ApiException catch (e) {
      GameAudio.error();
      if (mounted) showGameToast(context, errorFa(e.code));
    } catch (_) {
      if (mounted) showGameToast(context, errorFa('network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final p = widget.api.prefs;
    return GameScreenScaffold(
      title: 'تنظیمات',
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _section(
            'زبان',
            Row(
              children: [
                for (final o in [('fa', 'پارسی'), ('en', 'English')])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(o.$2),
                        selected: _lang == o.$1,
                        onSelected: (_) async {
                          GameAudio.click();
                          setState(() => _lang = o.$1);
                          await p.setString('hs_lang', o.$1);
                          try {
                            await widget.api.patchMe({'lang': o.$1});
                          } catch (_) {}
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _section(
            'صدا و موسیقی',
            Column(
              children: [
                _row(
                  'جلوه‌های صوتی',
                  Switch(
                    value: _sfx,
                    onChanged: (v) {
                      setState(() => _sfx = v);
                      p.setBool('hs_sfx', v);
                      if (v) GameAudio.click();
                    },
                  ),
                ),
                _row(
                  'موسیقی',
                  Switch(
                    value: _music,
                    onChanged: (v) async {
                      setState(() => _music = v);
                      await p.setBool('hs_music', v);
                      await GameAudio.syncMusic();
                    },
                  ),
                ),
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('بلندی صدا',
                      style: TextStyle(fontSize: 12, color: Colors.white54)),
                ),
                Slider(
                  value: _volume,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  onChanged: (v) {
                    setState(() => _volume = v);
                    p.setDouble('hs_volume', v);
                  },
                  onChangeEnd: (_) {
                    GameAudio.click();
                    GameAudio.syncMusic();
                  },
                ),
              ],
            ),
          ),
          _section(
            'اعلان‌ها',
            Column(
              children: [
                for (final (key, label) in _notifCats)
                  _row(
                    label,
                    Switch(
                      value: _notif[key] ?? true,
                      onChanged: (v) async {
                        setState(() => _notif[key] = v);
                        try {
                          await widget.api
                              .patchMe({'notifPrefs': {key: v}});
                          await _refreshMe();
                        } on ApiException catch (e) {
                          if (mounted) {
                            showGameToast(context, errorFa(e.code));
                            await _refreshMe();
                          }
                        } catch (_) {
                          if (mounted) {
                            showGameToast(context, errorFa('network'));
                            await _refreshMe();
                          }
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          _section(
            'حساب کاربری',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () {
                    Clipboard.setData(
                        ClipboardData(text: '${me.publicId}'));
                    showGameToast(context, 'کپی شد');
                  },
                  child: Row(
                    children: [
                      const Text('آیدی: ',
                          style: TextStyle(fontSize: 13, color: Colors.white70)),
                      Text(faNum(me.publicId),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 6),
                      const Text('⧉ کپی',
                          style: TextStyle(
                              fontSize: 12, color: GameColors.gold)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  me.nameChangeFree
                      ? '✓ تغییر نام رایگان'
                      : 'تغییر نام بعدی ${faNum(me.nameChangeCost)} سکه'
                          '${me.nameChangeNextFreeAt != null ? ' · رایگان بعدی: ${me.nameChangeNextFreeAt!.split('T').first}' : ''}',
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                          enableSuggestions: false,
                          autocorrect: false,
                        controller: _nameCtrl,
                        maxLength: 16,
                        decoration: _dec(me.username),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _busy ? null : _changeName,
                      style: FilledButton.styleFrom(
                          backgroundColor: GameColors.gold,
                          foregroundColor: const Color(0xFF2A1D00)),
                      child: const Text('تغییر نام'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (me.linked)
                  Text('✓ حساب شما متصل است (${me.email})',
                      style: const TextStyle(
                          fontSize: 13, color: Color(0xFF7BE0A8)))
                else ...[
                  const Divider(color: Colors.white12),
                  const Text('اتصال حساب ایمیلی',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text(
                      'با خروج از حساب، بدون ایمیل امکان بازیابی حساب مهمان وجود ندارد.',
                      style: TextStyle(fontSize: 11, color: Colors.white54)),
                  const SizedBox(height: 10),
                  TextField(
                      enableSuggestions: false,
                      autocorrect: false,
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    decoration: _dec('ایمیل'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                      enableSuggestions: false,
                      autocorrect: false,
                    controller: _pwCtrl,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                    decoration: _dec('گذرواژه'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _busy ? null : _link,
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2F9A68),
                        foregroundColor: Colors.white),
                    child: const Text('اتصال حساب'),
                  ),
                ],
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await widget.api.logout();
                          widget.onLoggedOut();
                        },
                  child: const Text('خروج از حساب'),
                ),
              ],
            ),
          ),
          Center(
            child: Text('نسخه $appVersion · سطح ${faNum(me.level)}',
                style: const TextStyle(fontSize: 11, color: Colors.white38)),
          ),
        ],
      ),
    );
  }
}
