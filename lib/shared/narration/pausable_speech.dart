import 'dart:async';

import '../../features/awakening_sky/domain/services/speech_service.dart';

/// Wraps a [SpeechService] so speech can wait while the app is out of sight.
///
/// A sentence cannot be paused halfway on every device's voice, so [pause]
/// cuts the sentence being spoken and [resume] says that same sentence again
/// from its start. A sentence asked for while paused waits for [resume]. For a
/// young child a short sentence heard again whole is easier to follow than one
/// picked up in the middle.
///
/// [stop] still ends speech at once: every waiting or speaking call returns
/// false, as with the voice underneath.
class PausableSpeech implements SpeechService {
  PausableSpeech(this._inner);

  final SpeechService _inner;

  /// Completed by [resume]; null while not paused.
  Completer<void>? _resumed;

  /// Bumped by [pause]: a sentence that was speaking across it is said again.
  int _pauses = 0;

  /// Bumped by [stop]: a sentence speaking or waiting across it gives up.
  int _stops = 0;

  bool get isPaused => _resumed != null;

  @override
  Future<bool> speak(
    String text, {
    double pitch = SpeechService.defaultPitch,
  }) async {
    final int stops = _stops;
    while (true) {
      final Completer<void>? waiting = _resumed;
      if (waiting != null) await waiting.future;
      if (stops != _stops) return false;
      final int pauses = _pauses;
      final bool spoken = await _inner.speak(text, pitch: pitch);
      if (stops != _stops) return false;
      if (pauses == _pauses) return spoken;
      // Paused while speaking: the sentence was cut, say it again on resume.
    }
  }

  /// Silences the voice; sentences wait until [resume].
  Future<void> pause() async {
    if (_resumed != null) return;
    _resumed = Completer<void>();
    _pauses++;
    await _inner.stop();
  }

  /// Lets waiting sentences speak; a cut sentence starts again from its start.
  void resume() {
    final Completer<void>? waiting = _resumed;
    _resumed = null;
    waiting?.complete();
  }

  @override
  Future<void> stop() async {
    _stops++;
    // Release whoever waits for resume (they see the stop and give up), but
    // stay paused for sentences asked for after this.
    final Completer<void>? waiting = _resumed;
    if (waiting != null) {
      _resumed = Completer<void>();
      waiting.complete();
    }
    await _inner.stop();
  }

  /// The voice underneath belongs to its provider: only waiting calls end here.
  @override
  Future<void> dispose() => stop();
}
