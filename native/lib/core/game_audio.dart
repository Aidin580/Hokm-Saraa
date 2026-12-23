import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Synthesized sound effects + generative music loop (native parity
/// with web src/lib/audio.ts + music.ts). Toggles/volume persist in
/// SharedPreferences keys hs_sfx / hs_music / hs_volume.
class GameAudio {
  GameAudio._();

  static SharedPreferences? _prefs;
  static AudioPlayer? _music;
  static bool _musicWanted = false;

  static void init(SharedPreferences prefs) {
    _prefs = prefs;
  }

  static bool get sfxOn => _prefs?.getBool('hs_sfx') ?? true;
  static bool get musicOn => _prefs?.getBool('hs_music') ?? true;
  static double get volume => (_prefs?.getDouble('hs_volume') ?? 0.7)
      .clamp(0.0, 1.0)
      .toDouble();

  static void setSfx(bool v) {
    _prefs?.setBool('hs_sfx', v);
  }

  static void setMusic(bool v) {
    _prefs?.setBool('hs_music', v);
    syncMusic();
  }

  static void setVolume(double v) {
    _prefs?.setDouble('hs_volume', v.clamp(0.0, 1.0));
    syncMusic();
  }

  static Future<void> _play(String name) async {
    if (!sfxOn || volume <= 0) return;
    try {
      final player = AudioPlayer();
      await player.setVolume(volume);
      await player.play(AssetSource('sfx/$name.wav'));
      player.onPlayerComplete.listen((_) => player.dispose());
    } catch (_) {
      // Audio is decoration; never break gameplay for it.
    }
  }

  static void click() => _play('click');
  static void playCard() => _play('play');
  static void coin() => _play('coin');
  static void error() => _play('error');
  static void trump() => _play('trump');
  static void turn() => _play('turn');
  static void collect() => _play('collect');
  static void deal() => _play('deal');
  static void hand() => _play('hand');
  static void win() => _play('win');
  static void lose() => _play('lose');

  static Future<void> _syncChain = Future<void>.value();

  /// Starts/stops the looping background music according to prefs.
  /// All calls are serialized through [_syncChain]: overlapping calls
  /// (rapid music toggle off/on, a sync racing a toggle) previously
  /// interleaved their awaited platform calls — a slow stop() from an
  /// earlier "off" would then dispose the freshly started player,
  /// leaving music silently dead (_musicWanted=true, _music=null)
  /// until the next toggle. The chain runs each sync to completion.
  static Future<void> syncMusic() {
    _syncChain = _syncChain.then((_) => _syncMusicNow()).catchError((_) {});
    return _syncChain;
  }

  static Future<void> _syncMusicNow() async {
    if (!musicOn || volume <= 0) {
      await _stopMusicNow();
      return;
    }
    final current = _music;
    if (current != null && _musicWanted) {
      try {
        await current.setVolume(volume);
      } catch (_) {}
      return;
    }
    // Also covers _musicWanted==true with _music==null (player died):
    // fall through and start a fresh one.
    AudioPlayer? player;
    try {
      player = AudioPlayer();
      await player.setVolume(volume);
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(AssetSource('sfx/music.wav'));
      _music = player;
      _musicWanted = true;
    } catch (_) {
      _musicWanted = false;
      if (player != null) {
        try {
          await player.dispose();
        } catch (_) {}
      }
    }
  }

  static Future<void> _stopMusicNow() async {
    final player = _music;
    _music = null;
    _musicWanted = false;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }
}
