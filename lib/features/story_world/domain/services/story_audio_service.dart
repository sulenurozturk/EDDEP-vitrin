/// Plays the bundled recordings of the stories (songs, the call to prayer).
///
/// The recordings are optional assets named `assets/audio/<name>.mp3`
/// (or `.m4a`, `.ogg`, `.wav`). Nothing is generated: when a recording is not
/// bundled, [isAvailable] is false and the story falls back to its visual
/// version. All methods are best-effort and never throw.
abstract interface class StoryAudioService {
  /// Whether a recording called [name] is bundled with the app.
  Future<bool> isAvailable(String name);

  /// Plays [name] from start to end. Completes when it finishes, is stopped,
  /// or cannot be played; returns true only if it played to the end.
  Future<bool> playToEnd(String name, {Duration maxDuration});

  /// Stops any recording that is playing.
  Future<void> stop();

  /// Holds the recording that is playing (the app went out of sight). The
  /// [playToEnd] call keeps waiting, and time held does not count towards its
  /// `maxDuration`.
  Future<void> pause();

  /// Plays a held recording on from where it was held.
  Future<void> resume();

  Future<void> dispose();
}
