import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/game_audio.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../game/hokm_ai.dart';
import '../widgets/game_background.dart';
import '../widgets/ui_kit.dart';
import '../core/strings.dart';

/// Offline setup (web OfflineSetup): length + difficulty segmented
/// controls. Free practice mode (no coin entry fee).
class OfflineSetupScreen extends StatefulWidget {
  final ApiClient api;
  final Me me;
  final AppConfig? cfg;
  final bool online;
  final void Function(int coins) onCoinsChanged;
  final void Function(Me me, int length, AiLevel level) onStartMatch;

  OfflineSetupScreen({
    super.key,
    required this.api,
    required this.me,
    required this.cfg,
    required this.online,
    required this.onCoinsChanged,
    required this.onStartMatch,
  });

  @override
  State<OfflineSetupScreen> createState() => _OfflineSetupScreenState();
}

class _OfflineSetupScreenState extends State<OfflineSetupScreen> {
  int _len = 3;
  AiLevel _level = AiLevel.medium;
  bool _busy = false;

  void _start() {
    if (_busy) return;
    setState(() => _busy = true);
    GameAudio.click();
    widget.onStartMatch(widget.me, _len, _level);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final sheetW = MediaQuery.sizeOf(context).width;
    final bodyF = (sheetW * 0.036).clamp(12.0, 14.0);
    final startF = (sheetW * 0.046).clamp(15.0, 18.0);
    final startH = (sheetW * 0.143).clamp(46.0, 56.0);
    return GameBackground(
      child: SafeArea(
        child: ScreenScaffold(
          title: s('offlineMode'),
          onBack: () => safePop(context),
          right: CoinsChip(coins: widget.me.coins),
          child: SlideUpIn(
            child: Container(
              padding: EdgeInsets.all(
                  (MediaQuery.sizeOf(context).width * 0.051)
                      .clamp(14.0, 20.0)),
              decoration: panelDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    s('offline_practice_desc'),
                    style: TextStyle(
                        fontSize: bodyF, color: Color(0xB3FFFFFF), height: 1.7),
                  ),
                  SizedBox(height: 20),
                  Text(s('matchLength'),
                      style: TextStyle(
                          fontSize: bodyF, fontWeight: FontWeight.bold)),
                  SizedBox(height: 8),
                  Segmented<int>(
                    value: _len,
                    options: [
                      (3, sf('hands_n', [faNum(3)])),
                      (5, sf('hands_n', [faNum(5)])),
                      (7, sf('hands_n', [faNum(7)])),
                    ],
                    onChange: (v) => setState(() => _len = v),
                  ),
                  SizedBox(height: 20),
                  Text(s('difficulty'),
                      style: TextStyle(
                          fontSize: bodyF, fontWeight: FontWeight.bold)),
                  SizedBox(height: 8),
                  Segmented<AiLevel>(
                    value: _level,
                    options: [
                      (AiLevel.easy, s('easy')),
                      (AiLevel.medium, s('medium')),
                      (AiLevel.hard, s('hard')),
                    ],
                    onChange: (v) => setState(() => _level = v),
                  ),
                  SizedBox(height: 20),
                  GameButton.green(
                    expand: true,
                    minHeight: startH,
                    fontSize: startF,
                    onPressed: !_busy ? _start : null,
                    child: Text(s('start_free')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
