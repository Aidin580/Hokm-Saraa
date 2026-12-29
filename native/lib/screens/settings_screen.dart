import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/update_service.dart';
import '../core/store_config.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';
import 'onboarding_screen.dart';
import '../core/strings.dart';

const _notifCats = [
  'friend_request',
  'friend_online',
  'invite',
  'result',
  'leaderboard',
  'announcement',
];

Map<String, String> get _catLabels => <String, String>{
  'friend_request': s('cat_friend_request'),
  'friend_online': s('cat_friend_online'),
  'invite': s('cat_invite'),
  'result': s('cat_result'),
  'leaderboard': s('cat_leaderboard'),
  'announcement': s('cat_announcement'),
};

/// Settings (web Settings.tsx): language, sound/music/volume, online-only
/// notification prefs and account panel (rename, link e-mail, logout).
class SettingsScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final bool online;
  final ValueChanged<Me> onMeChanged;
  final VoidCallback? onLoggedOut;

  SettingsScreen({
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

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  late Me _me;
  bool _sfx = true;
  bool _music = true;
  bool _reduceFx = false;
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
    _reduceFx = GameAudio.reduceFx;
    _volume = GameAudio.volume;
    // Ask Bazaar once when the screen opens (throttled inside the service):
    // fire-and-forget, the section rebuilds from the ValueNotifier.
    unawaited(UpdateService.instance.refresh());
    unawaited(UpdateService.instance.refreshAuto());
    WidgetsBinding.instance.addObserver(this);
  }

  /// Coming back from Bazaar (the user enabled auto-update there, or the
  /// download finished) has to re-read the state — otherwise this screen keeps
  /// showing the answer from before they left.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final hadWork = UpdateService.instance.info.value.hasUpdate;
    unawaited(UpdateService.instance.refresh(force: hadWork));
    unawaited(UpdateService.instance.refreshAuto());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  void _upd({bool? sfx, bool? music, double? volume, bool? reduceFx}) {
    setState(() {
      if (sfx != null) _sfx = sfx;
      if (music != null) _music = music;
      if (volume != null) _volume = volume;
      if (reduceFx != null) _reduceFx = reduceFx;
    });
    if (sfx != null) GameAudio.setSfx(sfx);
    if (music != null) GameAudio.setMusic(music);
    if (volume != null) GameAudio.setVolume(volume);
    if (reduceFx != null) GameAudio.setReduceFx(reduceFx);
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
      toastOk(s('saved_toast'));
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
      toastOk(s('linked'));
      await _refreshMe();
    } on ApiException catch (e) {
      toastErr(errorFa(e.code));
    } catch (_) {
      toastErr(errorFa('network'));
    }
  }

  Future<void> _deleteAccount() async {
    final delPw = TextEditingController();
    final confirmed = await showGameModal<bool>(
      context,
      title: s('deleteAccount'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s('deleteAccountWarn'),
              style: TextStyle(
                  fontSize: (MediaQuery.sizeOf(context).width * 0.033)
                      .clamp(11.0, 13.0),
                  height: 1.7,
                  color: Color(0xD9FFFFFF))),
          if (_me.linked) ...[
            SizedBox(height: 10),
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                spellCheckConfiguration:
                    SpellCheckConfiguration.disabled(),
                controller: delPw,
                enableSuggestions: false,
                autocorrect: false,
                obscureText: true,
                decoration: gameInputDecoration(s('password'),
                    padding: EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10)),
              ),
            ),
          ],
          SizedBox(height: 14),
          GameButton.red(
            expand: true,
            fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                .clamp(12.0, 14.0),
            onPressed: () => safePop(context, true),
            child: Text(s('deleteAccount')),
          ),
          SizedBox(height: 8),
          GameButton.ghost(
            expand: true,
            fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                .clamp(12.0, 14.0),
            onPressed: () => safePop(context, false),
            child: Text(s('cancel')),
          ),
        ],
      ),
    );
    final pw = delPw.text;
    delPw.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.deleteAccount(_me.linked ? pw : null);
    } on ApiException catch (e) {
      if (mounted) toastErr(errorFa(e.code));
      return;
    } catch (_) {
      if (mounted) toastErr(errorFa('network'));
      return;
    }
    if (!mounted) return;
    await _exitSession();
  }

  Future<void> _logout() async {
    try {
      await widget.api.logout();
    } catch (_) {}
    if (!mounted) return;
    await _exitSession();
  }

  Future<void> _exitSession() async {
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
    LangScope.of(context);
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final hintF = (sheetW * 0.028).clamp(9.5, 11.0);
    final smallF = (sheetW * 0.031).clamp(10.5, 12.0);
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('settings'),
          onBack: () => safePop(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _section(
                title: s('language'),
                child: Segmented<String>(
                  value: AppLang.code,
                  options: [
                    ('fa', s('lang_fa_name')),
                    ('en', 'English'),
                  ],
                  onChange: (v) {
                    AppLang.set(v);
                    if (widget.online) {
                      widget.api.patchMe({'lang': v}).catchError((_) => {});
                    }
                  },
                ),
              ),
              SizedBox(height: 16),
              _section(
                child: Column(
                  children: [
                    _toggleRow(s('sound_label'), _sfx, (v) => _upd(sfx: v)),
                    SizedBox(height: 12),
                    _toggleRow(s('music'), _music, (v) => _upd(music: v)),
                    SizedBox(height: 12),
                    _toggleRow(
                        s('reduce_fx'), _reduceFx, (v) => _upd(reduceFx: v)),
                    SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(s('reduce_fx_hint'),
                          style: TextStyle(
                              fontSize: hintF, color: Color(0x80FFFFFF))),
                    ),
                    SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(s('volume_label'),
                          style: TextStyle(
                              fontSize: smallF, color: Color(0x99FFFFFF))),
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: Color(0xFFE8C767),
                        thumbColor: Color(0xFFE8C767),
                        inactiveTrackColor: Color(0x33FFFFFF),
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
              // In-app update (Café Bazaar SDK). Works offline from our server —
              // it only ever talks to the Bazaar app on the device.
              SizedBox(height: 16),
              ValueListenableBuilder<UpdateInfo>(
                valueListenable: UpdateService.instance.info,
                builder: (context, info, _) => _updateSection(info),
              ),
              if (widget.online) ...[
                SizedBox(height: 16),
                _section(
                  title: s('notifications'),
                  child: Column(
                    children: [
                      for (final c in _notifCats)
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: _toggleRow(
                            _catLabels[c] ?? c,
                            _me.notifPrefs[c] != false,
                            (v) => _toggleNotif(c, v),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: 16),
                _accountSection(),
              ],
              SizedBox(height: 16),
              Text(sf('version_level', [appVersion, faNum(_me.level)]),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: smallF, color: Color(0x66FFFFFF))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section({String? title, required Widget child}) {
    return Container(
      padding: EdgeInsets.all(
            (MediaQuery.sizeOf(context).width * 0.041)
                .clamp(11.0, 16.0)),
      decoration: panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title,
                style: TextStyle(
                    fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                        .clamp(12.0, 14.0),
                    fontWeight: FontWeight.bold,
                    color: GameColors.gold)),
            SizedBox(height: 12),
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
            style: TextStyle(
                fontSize: (MediaQuery.sizeOf(context).width * 0.036)
                    .clamp(12.0, 14.0),
                fontWeight: FontWeight.bold)),
        ToggleSwitch(value: value, onChanged: onChanged),
      ],
    );
  }

  bool _updating = false;

  Future<void> _doUpdate() async {
    if (_updating) return;
    setState(() => _updating = true);
    await UpdateService.instance.startUpdate();
    if (mounted) setState(() => _updating = false);
  }

  /// In-app update block (BazaarUpdater): state line, the action button the
  /// gear badge points to, and the daily auto-update switch.
  String _installedLine(UpdateInfo info) => sf('update_installed_version', [
        info.installedVersion +
            (info.installedCode > 0 ? ' (${faNum(info.installedCode)})' : ''),
      ]);

  Widget _updateSection(UpdateInfo info) {
    final sheetW = MediaQuery.sizeOf(context).width;
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final smallF = (sheetW * 0.031).clamp(10.5, 12.0);

    if (info.status == UpdateStatus.unsupported) {
      // Myket/iOS/web builds: BazaarUpdater means nothing here, but the player
      // still deserves a way to the store page — of *this* build's store, which
      // is exactly what Myket's rules require (no other marketplace, no direct
      // APK download links inside the app).
      return _section(
        title: s('update_section'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s('update_store_only'),
                style: TextStyle(
                    fontSize: smallF, color: Color(0x80FFFFFF), height: 1.7)),
            SizedBox(height: 12),
            GameButton.ghost(
              expand: true,
              fontSize: bodyF,
              onPressed: () => unawaited(UpdateService.instance.openStorePage()),
              child: Text(sf('update_store_page', [s(StoreConfig.nameKey)])),
            ),
            if (info.installedVersion.isNotEmpty) ...[
              SizedBox(height: 10),
              Text(_installedLine(info),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: smallF, color: Color(0x66FFFFFF))),
            ],
          ],
        ),
      );
    }

    final (mark, statusText, hint, actionLabel, isPrimary) = switch (info.status) {
      UpdateStatus.latest => ('✓', s('update_latest'), null, s('update_recheck'), false),
      UpdateStatus.available => ('⬇', s('update_available'), null, s('update_now'), true),
      UpdateStatus.downloaded => (
          '⬇',
          s('update_downloaded'),
          s('update_downloaded_hint'),
          s('update_install'),
          true,
        ),
      UpdateStatus.checking => ('⏳', s('update_checking'), null, null, false),
      UpdateStatus.unknown => ('⚠', s('update_unknown'), s('update_unknown_hint'), null, false),
      _ => ('⏳', s('update_checking'), null, null, false),
    };

    return _section(
      title: s('update_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(mark,
                  style: TextStyle(
                      fontSize: bodyF,
                      color: isPrimary ? GameColors.gold : Color(0x99FFFFFF))),
              SizedBox(width: 8),
              Expanded(
                child: Text(statusText,
                    style: TextStyle(
                        fontSize: bodyF, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          if (hint != null) ...[
            SizedBox(height: 6),
            Text(hint!,
                style: TextStyle(
                    fontSize: smallF, color: Color(0x80FFFFFF), height: 1.7)),
          ],
          if (actionLabel != null) ...[
            SizedBox(height: 12),
            if (isPrimary)
              GameButton.red(
                expand: true,
                fontSize: bodyF,
                onPressed: _updating ? null : _doUpdate,
                // The badge the gear dot promised: a download mark on the button.
                child: Text('$actionLabel  ⬇'),
              )
            else
              GameButton.ghost(
                expand: true,
                fontSize: bodyF,
                onPressed: () =>
                    unawaited(UpdateService.instance.refresh(force: true)),
                child: Text(actionLabel!),
              ),
          ],
          SizedBox(height: 8),
          GameButton.ghost(
            expand: true,
            fontSize: smallF,
            onPressed: () => unawaited(UpdateService.instance.openStorePage()),
            child: Text(sf('update_store_page', [s(StoreConfig.nameKey)])),
          ),
          if (info.installedVersion.isNotEmpty) ...[
            SizedBox(height: 10),
            Text(_installedLine(info),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: smallF, color: Color(0x66FFFFFF))),
          ],
          ..._autoUpdateRows(info, bodyF, smallF),
        ],
      ),
    );
  }

  List<Widget> _autoUpdateRows(UpdateInfo info, double bodyF, double smallF) {
    // Only drawn once Bazaar has answered; unknown means the call was never
    // made (or the device has no Bazaar client) and there is nothing to offer.
    if (info.auto == AutoUpdateStatus.unknown) return const [];
    final on = info.auto == AutoUpdateStatus.enabled;
    final na = info.auto == AutoUpdateStatus.unsupported;
    return [
      SizedBox(height: 14),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(s('update_auto'),
              style:
                  TextStyle(fontSize: bodyF, fontWeight: FontWeight.bold)),
          Text(
            na ? s('update_auto_na') : (on ? s('update_auto_on') : s('update_auto_off')),
            style: TextStyle(
                fontSize: bodyF,
                fontWeight: FontWeight.bold,
                color: na
                    ? Color(0x99FFFFFF)
                    : (on ? GameColors.gold : Color(0xFFFF8A80))),
          ),
        ],
      ),
      if (!na) ...[
        SizedBox(height: 4),
        Text(s('update_auto_hint'),
            style: TextStyle(
                fontSize: smallF, color: Color(0x80FFFFFF), height: 1.7)),
      ],
      if (info.auto == AutoUpdateStatus.disabled) ...[
        SizedBox(height: 10),
        GameButton.ghost(
          expand: true,
          fontSize: bodyF,
          onPressed: () =>
              unawaited(UpdateService.instance.enableAutoUpdate()),
          child: Text(s('update_auto_enable')),
        ),
      ],
    ];
  }

  Widget _accountSection() {
    // Continuous fonts tied to the window width (390px baseline).
    final sheetW = MediaQuery.sizeOf(context).width;
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final smallF = (sheetW * 0.031).clamp(10.5, 12.0);
    final free = _me.nameChangeFree;
    final statusText = free
        ? s('free_rename_avail')
        : sf('cost_coins', [faNum(_me.nameChangeCost)]) +
            '${_me.nameChangeNextFreeAt != null ? ' · تغییر رایگان بعدی: ${faDateTime(parseServerDate(_me.nameChangeNextFreeAt) ?? DateTime.now().toUtc())}' : ''}';
    final canChange = _nameCtrl.text.trim().length >= 3;
    return _section(
      title: s('account'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: CopyIdChip(id: _me.publicId),
          ),
          SizedBox(height: 12),
          Text(statusText,
              style: TextStyle(
                  fontSize: smallF, color: Color(0x99FFFFFF))),
          SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                  controller: _nameCtrl,
                  maxLength: 16,
                  enableSuggestions: false,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: gameInputDecoration(_me.username,
                      padding: EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10)),
                  style: TextStyle(fontSize: bodyF),
                ),
              ),
              SizedBox(width: 8),
              GameButton.gold(
                onPressed: canChange ? _changeName : null,
                padding:
                    EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                minHeight: 0,
                fontSize: bodyF,
                child: Text(s('rename_btn')),
              ),
            ],
          ),
          SizedBox(height: 12),
          if (_me.linked)
            Text(sf('account_linked', [_me.email]),
                style: TextStyle(
                    fontSize: bodyF, color: Color(0xFF7BE0A8)))
          else ...[
            Container(
              padding: EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Color(0x1AFFFFFF)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(s('linkAccount'),
                      style: TextStyle(
                          fontSize: bodyF, fontWeight: FontWeight.bold)),
                  SizedBox(height: 4),
                  Text(
                    s('guest_warn'),
                    style: TextStyle(
                        fontSize: smallF,
                        height: 1.7,
                        color: Color(0x8CFFFFFF)),
                  ),
                  SizedBox(height: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                      controller: _emailCtrl,
                      enableSuggestions: false,
                      autocorrect: false,
                      keyboardType: TextInputType.emailAddress,
                      decoration: gameInputDecoration(s('email'),
                          padding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10)),
                    ),
                  ),
                  SizedBox(height: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(spellCheckConfiguration: SpellCheckConfiguration.disabled(), 
                      controller: _pwCtrl,
                      enableSuggestions: false,
                      autocorrect: false,
                      obscureText: true,
                      decoration: gameInputDecoration(
                          s('password'),
                          padding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10)),
                    ),
                  ),
                  SizedBox(height: 8),
                  GameButton.green(
                    expand: true,
                    fontSize: bodyF,
                    onPressed: _link,
                    child: Text(s('linkAccount')),
                  ),
                ],
              ),
            ),
          ],
          SizedBox(height: 12),
          GameButton.ghost(
            expand: true,
            fontSize: bodyF,
            onPressed: _logout,
            child: Text(s('logout')),
          ),
          SizedBox(height: 8),
          GameButton.red(
            expand: true,
            fontSize: bodyF,
            onPressed: _deleteAccount,
            child: Text(s('deleteAccount')),
          ),
        ],
      ),
    );
  }
}
