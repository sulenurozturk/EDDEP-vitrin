import 'package:flutter/widgets.dart';

/// Plays the short animated film clips of the stories.
///
/// The clips are optional assets (see the service's table of clips). Nothing
/// is generated: when a clip is not bundled, [play] returns false at once and
/// the drawn picture of the scene simply stays. Clips are always silent; voices,
/// music and ambience are managed separately. All methods are best-effort and
/// never throw.
abstract interface class StoryClipService {
  /// Plays clip [name] from start to end over the story picture. Completes when
  /// it finishes, is stopped, or cannot be played; returns true only if it
  /// played to the end.
  Future<bool> play(String name);

  /// The picture of the clip that is playing, or rests on its last frame;
  /// empty before the first clip and after [release].
  Widget buildView();

  /// Stops the clip that is playing. The last shown frame stays on screen.
  Future<void> stop();

  /// Holds the clip that is playing (the app went out of sight). The [play]
  /// call keeps waiting, and time held does not count towards its limit.
  Future<void> pause();

  /// Plays a held clip on from where it was held.
  Future<void> resume();

  /// Stops and takes the film off the screen, freeing its resources.
  Future<void> release();

  Future<void> dispose();
}
