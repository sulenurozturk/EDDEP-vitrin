import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../domain/services/intro_video_playback.dart';

/// [IntroVideoPlayback] backed by the `video_player` plugin (with
/// `video_player_win` on Windows). The clip is bundled as an asset.
///
/// The film is paused while the app is in the background and goes on when it
/// comes back; waiting for a part of the film follows the film's own position,
/// never the wall clock.
class VideoPlayerIntroPlayback
    with WidgetsBindingObserver
    implements IntroVideoPlayback {
  /// [volume] is the sound level of the film (0..1), read when it is
  /// prepared. Silent by default; a film with Lila's voice passes the parents'
  /// speech volume.
  VideoPlayerIntroPlayback({
    this.asset = defaultAsset,
    double Function()? volume,
  }) : _volume = volume ?? (() => 0);

  static const String defaultAsset = 'assets/video/awakening_sky.mp4';

  final String asset;
  final double Function() _volume;
  VideoPlayerController? _controller;
  Completer<void>? _pending;
  bool _disposed = false;

  /// How long the position may stand still (while the app is in front) before
  /// the decoder counts as stuck and the wait gives up.
  static const Duration stallLimit = Duration(seconds: 10);

  /// The app is not in front: the film is held and time does not count.
  bool _inBackground = false;

  /// The film was playing when the app left; it goes on when it is back.
  bool _pausedByLifecycle = false;
  bool _observing = false;

  @override
  double get aspectRatio {
    final double? ratio = _controller?.value.aspectRatio;
    return ratio == null || ratio <= 0 ? 9 / 16 : ratio;
  }

  @override
  Future<bool> prepare() async {
    if (_disposed) return false;
    // A film that is not bundled is skipped at once, without asking the
    // platform player (which may take long to fail).
    if (!await _isBundled()) return false;
    if (_disposed) return false;
    try {
      final VideoPlayerController controller = VideoPlayerController.asset(
        asset,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _controller = controller;
      await controller.initialize().timeout(const Duration(seconds: 10));
      if (_disposed) return false;
      await controller.setVolume(_volume().clamp(0.0, 1.0));
      await controller.setLooping(false);
      if (controller.value.isInitialized && !_observing) {
        _observing = true;
        WidgetsBinding.instance.addObserver(this);
      }
      return controller.value.isInitialized;
    } catch (_) {
      await _release();
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final VideoPlayerController? controller = _controller;
    if (controller == null || _disposed) return;
    if (state == AppLifecycleState.resumed) {
      _inBackground = false;
      if (_pausedByLifecycle) {
        _pausedByLifecycle = false;
        unawaited(_safely(controller.play));
      }
      return;
    }
    _inBackground = true;
    if (controller.value.isPlaying) {
      _pausedByLifecycle = true;
      unawaited(_safely(controller.pause));
    }
  }

  Future<void> _safely(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Best effort.
    }
  }

  Future<bool> _isBundled() async {
    try {
      final AssetManifest manifest = await AssetManifest.loadFromAssetBundle(
        rootBundle,
      );
      return manifest.listAssets().contains(asset);
    } catch (_) {
      // An unreadable manifest: let the player try.
      return true;
    }
  }

  @override
  Widget buildView() {
    final VideoPlayerController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return VideoPlayer(controller);
  }

  @override
  Future<void> playUntil(Duration until) => _play(null, until);

  @override
  Future<void> playSegment(Duration from, Duration to) => _play(from, to);

  @override
  Future<void> showFrame(Duration position) async {
    final VideoPlayerController? controller = _controller;
    if (controller == null || _disposed) return;
    _cancelPending();
    _pausedByLifecycle = false;
    try {
      await controller.pause();
      await controller.seekTo(position);
    } catch (_) {
      // Best effort.
    }
  }

  Future<void> _play(Duration? from, Duration to) async {
    final VideoPlayerController? controller = _controller;
    if (controller == null || _disposed) return;
    _cancelPending();
    final Completer<void> done = _pending = Completer<void>();
    Timer? watchdog;

    void onTick() {
      final VideoPlayerValue value = controller.value;
      if (value.hasError ||
          value.position >= to ||
          (value.isCompleted && !done.isCompleted)) {
        if (!done.isCompleted) done.complete();
      }
    }

    try {
      // Already resting on the start pose: go on from there, no seek needed.
      if (from != null &&
          (controller.value.position - from).abs() >
              const Duration(milliseconds: 300)) {
        await controller.seekTo(from);
      }
      controller.addListener(onTick);
      await controller.play();
      if (_inBackground && !_disposed) {
        // The app left while the film was starting: hold it until it is back.
        _pausedByLifecycle = true;
        await controller.pause();
      }
      // Follows the film's position, not the clock: only a decoder whose
      // position stands still for [stallLimit] while the app is in front is
      // given up on. Time in the background does not count.
      final Stopwatch still = Stopwatch()..start();
      Duration lastPosition = controller.value.position;
      watchdog = Timer.periodic(const Duration(milliseconds: 500), (_) {
        final Duration position = controller.value.position;
        if (_inBackground || position != lastPosition) {
          lastPosition = position;
          still.reset();
        } else if (still.elapsed >= stallLimit && !done.isCompleted) {
          done.complete();
        }
      });
      await done.future;
    } catch (_) {
      // Fall through and pause.
    } finally {
      watchdog?.cancel();
      controller.removeListener(onTick);
    }
    // A newer request took over: it owns the playback state now.
    if (_disposed || !identical(_pending, done)) return;
    _pausedByLifecycle = false;
    try {
      await controller.pause();
    } catch (_) {
      // Best effort.
    }
  }

  void _cancelPending() {
    final Completer<void>? pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  Future<void> _release() async {
    final VideoPlayerController? controller = _controller;
    _controller = null;
    _pausedByLifecycle = false;
    if (_observing) {
      _observing = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    try {
      await controller?.dispose();
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _cancelPending();
    await _release();
  }
}
