import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../domain/services/story_clip_service.dart';

/// Which part of which bundled film a clip is.
class ClipSpec {
  const ClipSpec(this.asset, this.start, [this.end, this.sound = false]);

  /// Whether the clip is heard (a film that speaks by itself).
  final bool sound;

  final String asset;
  final Duration start;

  /// Where the clip stops and rests on its frame; null plays to the film's end.
  final Duration? end;
}

/// [StoryClipService] backed by `video_player` and the app's asset bundle.
///
/// The picnic story is `assets/videos/picnic/picnic_film.mp4`, heard with its
/// own voices. The seed story is one 30 s film, `assets/videos/seed_story/seed_journey.mp4`
/// (silent), cut into the clips below. Its first 2 s still show the page the
/// film was made from (buttons and cards) and are never played. A clip that
/// ends rests on its last frame, so the child chooses in a calm pose; the next
/// clip goes on from there.
class VideoPlayerStoryClipService implements StoryClipService {
  VideoPlayerStoryClipService({double Function()? volume})
    : _volume = volume ?? (() => 1);

  /// How loud clips with sound play (0..1), read when a clip starts.
  final double Function() _volume;

  static const String _seedFilm = 'assets/videos/seed_story/seed_journey.mp4';
  static const Duration _longest = Duration(minutes: 2);

  /// The clips of the seed story and where they are in the film.
  static const Map<String, ClipSpec> specs = <String, ClipSpec>{
    // Lila walks into the meadow and kneels by the seed.
    'walk': ClipSpec(
      _seedFilm,
      Duration(milliseconds: 2000),
      Duration(milliseconds: 6400),
    ),
    // The seed rests in the soft soil; Lila watches it.
    'settle': ClipSpec(
      _seedFilm,
      Duration(milliseconds: 12000),
      Duration(milliseconds: 19000),
    ),
    // The rain cloud comes, rain falls, a sprout wakes, the sun rises.
    'rain': ClipSpec(_seedFilm, Duration(milliseconds: 19500)),
    // The picnic film. Every part is followed by its held last frame, so a
    // stop that comes a little late shows nothing of the next part.
    'picnic_intro': ClipSpec(
      _picnic,
      Duration(milliseconds: 0),
      Duration(milliseconds: 27541),
      true,
    ),
    'picnic_orange': ClipSpec(
      _picnic,
      Duration(milliseconds: 28125),
      Duration(milliseconds: 36125),
      true,
    ),
    'picnic_orangeBack': ClipSpec(
      _picnic,
      Duration(milliseconds: 36708),
      Duration(milliseconds: 40083),
      true,
    ),
    'picnic_apple': ClipSpec(
      _picnic,
      Duration(milliseconds: 40666),
      Duration(milliseconds: 50666),
      true,
    ),
    'picnic_pearDance': ClipSpec(
      _picnic,
      Duration(milliseconds: 51250),
      Duration(milliseconds: 56291),
      true,
    ),
    'picnic_pear': ClipSpec(
      _picnic,
      Duration(milliseconds: 56875),
      Duration(milliseconds: 66875),
      true,
    ),
    'picnic_orangeHide': ClipSpec(
      _picnic,
      Duration(milliseconds: 67458),
      Duration(milliseconds: 73500),
      true,
    ),
    'picnic_allIn': ClipSpec(
      _picnic,
      Duration(milliseconds: 74083),
      Duration(milliseconds: 82083),
      true,
    ),
    'picnic_walk': ClipSpec(
      _picnic,
      Duration(milliseconds: 82666),
      Duration(milliseconds: 107750),
      true,
    ),
    'picnic_spread': ClipSpec(
      _picnic,
      Duration(milliseconds: 108333),
      Duration(milliseconds: 117875),
      true,
    ),
    'picnic_meal': ClipSpec(
      _picnic,
      Duration(milliseconds: 118458),
      Duration(milliseconds: 137458),
      true,
    ),
    'picnic_tidy': ClipSpec(
      _picnic,
      Duration(milliseconds: 138041),
      Duration(milliseconds: 150625),
      true,
    ),
    // The ball game in the park, cut the same way.
    'park_intro': ClipSpec(
      _park,
      Duration(milliseconds: 0),
      Duration(milliseconds: 30166),
      true,
    ),
    'park_again': ClipSpec(
      _park,
      Duration(milliseconds: 30750),
      Duration(milliseconds: 36791),
      true,
    ),
    'park_red': ClipSpec(
      _park,
      Duration(milliseconds: 37375),
      Duration(milliseconds: 44416),
      true,
    ),
    // The end of the red ball's part: "now, which one is the blue ball?"
    'park_askBlue': ClipSpec(
      _park,
      Duration(milliseconds: 41375),
      Duration(milliseconds: 44416),
      true,
    ),
    'park_blue': ClipSpec(
      _park,
      Duration(milliseconds: 45000),
      Duration(milliseconds: 52041),
      true,
    ),
    'park_yellow': ClipSpec(
      _park,
      Duration(milliseconds: 52625),
      Duration(milliseconds: 59666),
      true,
    ),
    'park_play': ClipSpec(
      _park,
      Duration(milliseconds: 60250),
      Duration(milliseconds: 74333),
      true,
    ),
  };

  static const String _park = 'assets/videos/park/park_film.mp4';
  static const String _picnic = 'assets/videos/picnic/picnic_film.mp4';

  final ValueNotifier<VideoPlayerController?> _current =
      ValueNotifier<VideoPlayerController?>(null);
  String? _asset;
  Completer<void>? _playing;
  bool _disposed = false;

  /// Bumped by [play], [stop] and [release]. A [play] that is still loading
  /// when it changes must not start, and drops what it just created.
  int _generation = 0;

  /// Set by [pause]: the clip is held and its playing time stands still.
  bool _paused = false;

  /// Measures how long the current clip has really played (not while held).
  Stopwatch? _clock;

  Future<bool> _isBundled(String path) async {
    try {
      final AssetManifest manifest = await AssetManifest.loadFromAssetBundle(
        rootBundle,
      );
      return manifest.listAssets().contains(path);
    } catch (_) {
      // Treat an unreadable manifest as "not bundled".
      return false;
    }
  }

  /// The controller of [asset], reused while clips of the same film follow
  /// each other.
  ///
  /// Returns null when the clip cannot be loaded or [generation] is no longer
  /// current (a stop or a newer clip came while it was loading).
  Future<VideoPlayerController?> _controllerFor(
    String asset,
    int generation,
  ) async {
    bool stale() => _disposed || generation != _generation;
    final VideoPlayerController? held = _current.value;
    if (held != null && _asset == asset) return stale() ? null : held;
    await _drop();
    if (stale()) return null;
    final VideoPlayerController controller = VideoPlayerController.asset(
      asset,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    try {
      await controller.initialize().timeout(const Duration(seconds: 10));
      await controller.setVolume(0);
      await controller.setLooping(false);
    } catch (_) {
      await controller.dispose();
      return null;
    }
    if (stale()) {
      try {
        await controller.dispose();
      } catch (_) {
        // Best effort.
      }
      return null;
    }
    _asset = asset;
    _current.value = controller;
    return controller;
  }

  Future<void> _drop() async {
    final VideoPlayerController? old = _current.value;
    _current.value = null;
    _asset = null;
    try {
      await old?.dispose();
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<bool> play(String name) async {
    // Clips that are not cut from the main film are whole files named after
    // the clip (for example a short clip of Lila jumping for joy).
    final ClipSpec spec =
        specs[name] ??
        ClipSpec('assets/videos/seed_story/$name.mp4', Duration.zero);
    if (_disposed) return false;
    // A newer clip supersedes whatever is playing or still loading.
    final int generation = ++_generation;
    bool stale() => _disposed || generation != _generation;
    if (!await _isBundled(spec.asset) || stale()) return false;
    _endPlaying();
    final VideoPlayerController? controller = await _controllerFor(
      spec.asset,
      generation,
    );
    if (controller == null || stale()) return false;

    final Completer<void> done = _playing = Completer<void>();
    final Stopwatch clock = _clock = Stopwatch();
    if (!_paused) clock.start();
    bool finished = false;

    void onTick() {
      final VideoPlayerValue value = controller.value;
      if (value.hasError) {
        if (!done.isCompleted) done.complete();
      } else if (value.isCompleted ||
          (spec.end != null && value.position >= spec.end!)) {
        finished = true;
        if (!done.isCompleted) done.complete();
      }
    }

    try {
      await controller.setVolume(spec.sound ? _volume().clamp(0.0, 1.0) : 0);
      await controller.seekTo(spec.start);
      if (stale()) return false;
      controller.addListener(onTick);
      await controller.play();
      if (stale()) {
        // stop() or release() came while the clip was starting.
        finished = false;
        return false;
      }
      // Started while the app was out of sight: hold it until it is back.
      if (_paused) await controller.pause();
      await _untilPlayed(done, clock);
    } catch (_) {
      finished = false;
    } finally {
      controller.removeListener(onTick);
      if (!_disposed && identical(_current.value, controller)) {
        try {
          // Rest on the last frame: a safe pose for the child's choice.
          await controller.pause();
        } catch (_) {
          // Best effort.
        }
      }
    }
    return finished;
  }

  /// Waits for [done], giving up once the clip has played for [_longest].
  /// Time held by [pause] does not count: the clock stands still meanwhile.
  Future<void> _untilPlayed(Completer<void> done, Stopwatch clock) async {
    while (!done.isCompleted) {
      final Duration left = _longest - clock.elapsed;
      if (left <= Duration.zero) return;
      await done.future.timeout(
        _paused ? const Duration(seconds: 1) : left,
        onTimeout: () {},
      );
    }
  }

  @override
  Widget buildView() => _ClipView(current: _current);

  @override
  Future<void> stop() async {
    _generation++;
    _endPlaying();
  }

  @override
  Future<void> pause() async {
    if (_disposed || _paused) return;
    _paused = true;
    _clock?.stop();
    if (!_isPlaying) return;
    try {
      await _current.value?.pause();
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
      await _current.value?.play();
    } catch (_) {
      // Best effort.
    }
  }

  /// A clip is under way (not finished, not stopped).
  bool get _isPlaying {
    final Completer<void>? playing = _playing;
    return playing != null && !playing.isCompleted;
  }

  void _endPlaying() {
    final Completer<void>? playing = _playing;
    if (playing != null && !playing.isCompleted) playing.complete();
  }

  @override
  Future<void> release() async {
    await stop();
    await _drop();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await release();
    _current.dispose();
  }
}

/// Shows the film filling the whole picture (cropped, never stretched).
class _ClipView extends StatelessWidget {
  const _ClipView({required this.current});

  final ValueListenable<VideoPlayerController?> current;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerController?>(
      valueListenable: current,
      builder: (BuildContext context, VideoPlayerController? controller, _) {
        if (controller == null || !controller.value.isInitialized) {
          return const SizedBox.shrink();
        }
        final Size size = controller.value.size;
        return ExcludeSemantics(
          child: IgnorePointer(
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: VideoPlayer(controller),
              ),
            ),
          ),
        );
      },
    );
  }
}
