import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Synthesized sound effects + generative music loop (native parity
/// with web src/lib/audio.ts + music.ts). Toggles/volume persist in
/// SharedPreferences keys hs_sfx / hs_music / hs_volume.
class GameAudio {
  GameAudio._();

  /// Mixing audio context with NO Android audio-focus requests, for
  /// both the music loop and every SFX player. With the default
  /// (AndroidAudioFocus.gain) each short SFX — above all the button
  /// click that precedes almost every navigation — steals focus from
  /// the music player and Android silences/pauses the music; nothing
  /// ever resumed it, so it stayed dead until the user toggled music
  /// off/on in Settings (a fresh player), then died again on the back
  /// button's click. AudioFocus.none lets music and SFX coexist and
  /// mix, like the single WebAudio context on web.
  static final AudioContext _mixContext = AudioContext(
    android: const AudioContextAndroid(
      audioFocus: AndroidAudioFocus.none,
    ),
  );

  static SharedPreferences? _prefs;
  static AudioPlayer? _music;
  static bool _musicWanted = false;
  static StreamSubscription<PlayerState>? _musicSub;
  static DateTime? _lastAutoHeal;

  /// True while the app is in the background (lifecycle paused):
  /// music must only play while the game is in the foreground.
  /// syncMusic() honors this (pauses and stays paused), the
  /// state-change self-heal ignores it, resumeMusic() clears it.
  static bool _musicSuspended = false;

  static void init(SharedPreferences prefs) {
    _prefs = prefs;
  }

  static bool get sfxOn => _prefs?.getBool('hs_sfx') ?? true;
  static bool get musicOn => _prefs?.getBool('hs_music') ?? true;
  static bool get reduceFx => _prefs?.getBool('hs_fx_reduced') ?? false;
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

  static void setReduceFx(bool v) {
    _prefs?.setBool('hs_fx_reduced', v);
  }

  static void setVolume(double v) {
    _prefs?.setDouble('hs_volume', v.clamp(0.0, 1.0));
    syncMusic();
  }

  /// Small round-robin pool of SFX players. Creating a fresh
  /// AudioPlayer per click (the old flow) churns native player
  /// allocation on weak phones and delays the sound; pool slots
  /// are stopped and replayed instead.
  static final List<AudioPlayer> _sfxPool =
      List.generate(4, (_) => AudioPlayer());
  static int _sfxNext = 0;

  static Future<void> _play(String name) async {
    if (!sfxOn || volume <= 0) return;
    final player = _sfxPool[_sfxNext];
    _sfxNext = (_sfxNext + 1) % _sfxPool.length;
    try {
      await player.stop();
      await player.setVolume(volume);
      await player.play(AssetSource('sfx/$name.wav'), ctx: _mixContext);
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
  ///
  /// Called from app start (loading screen), every route push/pop
  /// (RouteObserver in main.dart), app resume, and the toggles — it
  /// is idempotent and ensures a live player is actually playing
  /// (resume/replay/recreate), not merely existing.
  static Future<void> syncMusic() {
    _syncChain = _syncChain.then((_) => _syncMusicNow()).catchError((_) {});
    return _syncChain;
  }

  /// Pause the music because the app left the foreground. The
  /// player is kept (not stopped/disposed) for a fast resume;
  /// serialized through [_syncChain] like every other music op.
  static Future<void> suspendMusic() {
    _musicSuspended = true;
    _syncChain = _syncChain.then((_) async {
      final player = _music;
      if (player == null) return;
      try {
        await player.pause();
      } catch (_) {}
    }).catchError((_) {});
    return _syncChain;
  }

  /// Back in the foreground: clear the suspension and re-sync
  /// (resumes the kept player via the normal ensure-playing path).
  static Future<void> resumeMusic() {
    _musicSuspended = false;
    return syncMusic();
  }

  static Future<void> _syncMusicNow() async {
    if (_musicSuspended) {
      final player = _music;
      if (player != null) {
        try {
          await player.pause();
        } catch (_) {}
      }
      return;
    }
    if (!musicOn || volume <= 0) {
      await _stopMusicNow();
      return;
    }
    final current = _music;
    if (current != null && _musicWanted) {
      try {
        await current.setVolume(volume);
      } catch (_) {}
      final st = current.state;
      // With ReleaseMode.loop the Dart player reports `completed` on
      // every loop wrap while native playback continues — that is
      // NOT a dead player, never restart on it.
      if (st == PlayerState.playing || st == PlayerState.completed) {
        return;
      }
      if (st == PlayerState.paused) {
        try {
          await current.resume();
          return;
        } catch (_) {
          // fall through: recreate below
        }
      } else if (st == PlayerState.stopped) {
        try {
          await current.play(AssetSource('sfx/music.wav'),
              ctx: _mixContext);
          return;
        } catch (_) {
          // fall through: recreate below
        }
      }
      // Disposed or unrecoverable: drop it and start a fresh player.
      await _discardMusic(current);
    }
    // Also covers _musicWanted==true with _music==null (player died):
    // fall through and start a fresh one.
    AudioPlayer? player;
    try {
      player = AudioPlayer();
      await player.setVolume(volume);
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(AssetSource('sfx/music.wav'), ctx: _mixContext);
      _music = player;
      _musicWanted = true;
      _musicSub?.cancel();
      _musicSub = player.onPlayerStateChanged.listen((s) {
        // Self-heal unexpected pauses (system audio interruption):
        // re-sync shortly after, throttled so a stubborn interruption
        // cannot spin the platform channel. `completed` is ignored:
        // it fires on every loop wrap while playback continues.
        if (s != PlayerState.paused && s != PlayerState.stopped) return;
        if (!_musicWanted || !musicOn || volume <= 0) return;
        if (_musicSuspended) return; // intentional background pause
        final now = DateTime.now();
        if (_lastAutoHeal != null &&
            now.difference(_lastAutoHeal!) <
                const Duration(milliseconds: 1500)) {
          return;
        }
        _lastAutoHeal = now;
        Future.delayed(const Duration(milliseconds: 300), () {
          if (_musicWanted && !_musicSuspended) syncMusic();
        });
      });
    } catch (_) {
      _musicWanted = false;
      if (player != null) {
        try {
          await player.dispose();
        } catch (_) {}
      }
    }
  }

  static Future<void> _discardMusic(AudioPlayer player) async {
    if (identical(_music, player)) _music = null;
    _musicWanted = false;
    await _musicSub?.cancel();
    _musicSub = null;
    try {
      await player.dispose();
    } catch (_) {}
  }

  static Future<void> _stopMusicNow() async {
    final player = _music;
    _music = null;
    _musicWanted = false;
    await _musicSub?.cancel();
    _musicSub = null;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }
}
