import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import '../domain/services/story_audio_service.dart';

/// [StoryAudioService] backed by `audioplayers` and the app's asset bundle.
///
/// Songs follow the parents' song volume ([songVolume], 0..1). The call to
/// prayer always plays at full level: only the device volume changes it, so
/// an app setting can never silence it by accident.
class AudioplayersStoryAudioService implements StoryAudioService {
  AudioplayersStoryAudioService({double Function()? songVolume})
    : _songSetting = songVolume ?? (() => 1);

  static const List<String> _extensions = <String>[
    '.mp3',
    '.m4a',
    '.ogg',
    '.wav',
  ];
  static const String _callToPrayer = 'ezan';

  final double Function() _songSetting;

  AudioPlayer? _player;
  Completer<void>? _playing;
  String? _playingName;
  bool _disposed = false;

  /// Bumped by [stop]: a [playToEnd] that is still loading when it changes
  /// must not start (or keep) its sound.
  int _generation = 0;

  /// Set by [pause]: the song is held and its playing time stands still.
  bool _paused = false;

  /// Measures how long the current song has really played (not while held).
  Stopwatch? _clock;

  double _levelFor(String name) =>
      name == _callToPrayer ? 1 : _songSetting().clamp(0.0, 1.0);

  Future<String?> _find(String name) async {
    try {
      final AssetManifest manifest = await AssetManifest.loadFromAssetBundle(
        rootBundle,
      );
      for (final String extension in _extensions) {
        final String path = 'assets/audio/$name$extension';
        if (manifest.listAssets().contains(path)) return path;
      }
    } catch (_) {
      // Treat an unreadable manifest as "not bundled".
    }
    return null;
  }

  @override
  Future<bool> isAvailable(String name) async => await _find(name) != null;

  @override
  Future<bool> playToEnd(
    String name, {
    Duration maxDuration = const Duration(minutes: 5),
  }) async {
    // Each song takes its own generation, so a song abandoned by stop() can
    // never stop a newer one when it wakes up.
    final int generation = ++_generation;
    bool stale() => _disposed || generation != _generation;
    if (stale()) return false;
    final String? path = await _find(name);
    if (path == null || stale()) return false;

    final Completer<void> done = _playing = Completer<void>();
    _playingName = name;
    final Stopwatch clock = _clock = Stopwatch();
    if (!_paused) clock.start();
    bool finished = false;
    StreamSubscription<void>? subscription;
    try {
      final AudioPlayer player = _player ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setVolume(_levelFor(name));
      if (stale()) return false;
      subscription = player.onPlayerComplete.listen((_) {
        finished = true;
        if (!done.isCompleted) done.complete();
      });
      await player.play(AssetSource(path.replaceFirst('assets/', '')));
      if (stale()) {
        // stop() came while the song was still loading: it was a no-op then,
        // so silence what has just started.
        finished = false;
        await player.stop();
        return false;
      }
      // Started while the app was out of sight: hold it until it is back.
      if (_paused) await player.pause();
      await _untilPlayed(done, clock, maxDuration);
    } catch (_) {
      finished = false;
    } finally {
      await subscription?.cancel();
      if (identical(_playing, done)) _playingName = null;
    }
    return finished && !stale();
  }

  /// Waits for [done], giving up once the song has played for [limit]. Time
  /// held by [pause] does not count: the clock stands still meanwhile.
  Future<void> _untilPlayed(
    Completer<void> done,
    Stopwatch clock,
    Duration limit,
  ) async {
    while (!done.isCompleted) {
      final Duration left = limit - clock.elapsed;
      if (left <= Duration.zero) return;
      await done.future.timeout(
        _paused ? const Duration(seconds: 1) : left,
        onTimeout: () {},
      );
    }
  }

  /// Applies the parents' song volume to a song that is playing right now.
  Future<void> refreshVolume() async {
    final String? name = _playingName;
    if (_disposed || name == null) return;
    try {
      await _player?.setVolume(_levelFor(name));
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    final Completer<void>? playing = _playing;
    if (playing != null && !playing.isCompleted) playing.complete();
    try {
      await _player?.stop();
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> pause() async {
    if (_disposed || _paused) return;
    _paused = true;
    _clock?.stop();
    if (!_isPlaying) return;
    try {
      await _player?.pause();
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> resume() async {
    if (_disposed || !_paused) return;
    _paused = false;
    _clock?.start();
    if (!_isPlaying) return;
    try {
      await _player?.resume();
    } catch (_) {
      // Best effort.
    }
  }

  /// A song is under way (not finished, not stopped).
  bool get _isPlaying {
    final Completer<void>? playing = _playing;
    return playing != null && !playing.isCompleted;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    try {
      await _player?.dispose();
    } catch (_) {
      // Best effort.
    }
    _player = null;
  }
}
