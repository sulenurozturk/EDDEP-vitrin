import 'package:eddep/features/story_world/domain/services/story_clip_service.dart';
import 'package:flutter/widgets.dart';

/// Stands in for the bundled film clips. By default no clip is bundled.
class FakeStoryClips implements StoryClipService {
  FakeStoryClips({this.available = const <String>{}});

  /// Names of clips that count as bundled (they finish at once).
  final Set<String> available;

  /// Clips that were played, in order.
  final List<String> played = <String>[];

  @override
  Future<bool> play(String name) async {
    if (!available.contains(name)) return false;
    played.add(name);
    return true;
  }

  @override
  Widget buildView() => const SizedBox.shrink();

  @override
  Future<void> stop() async {}

  @override
  Future<void> release() async {}

  int pauses = 0;
  int resumes = 0;

  @override
  Future<void> pause() async => pauses++;

  @override
  Future<void> resume() async => resumes++;

  @override
  Future<void> dispose() async {}
}
