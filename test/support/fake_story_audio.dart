import 'dart:async';

import 'package:eddep/features/story_world/domain/services/story_audio_service.dart';

/// Stands in for the bundled recordings. By default no recording is bundled.
class FakeStoryAudio implements StoryAudioService {
  FakeStoryAudio({this.available = const <String>{}});

  /// Names of recordings that count as bundled.
  final Set<String> available;

  /// Recordings that were played, in order.
  final List<String> played = <String>[];
  int stops = 0;

  /// Completes the recording that is playing right now.
  Completer<void>? current;

  @override
  Future<bool> isAvailable(String name) async => available.contains(name);

  @override
  Future<bool> playToEnd(
    String name, {
    Duration maxDuration = const Duration(minutes: 5),
  }) async {
    if (!available.contains(name)) return false;
    played.add(name);
    final Completer<void> done = current = Completer<void>();
    await done.future;
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
    final Completer<void>? playing = current;
    if (playing != null && !playing.isCompleted) playing.complete();
  }

  int pauses = 0;
  int resumes = 0;

  @override
  Future<void> pause() async => pauses++;

  @override
  Future<void> resume() async => resumes++;

  @override
  Future<void> dispose() async {}
}
