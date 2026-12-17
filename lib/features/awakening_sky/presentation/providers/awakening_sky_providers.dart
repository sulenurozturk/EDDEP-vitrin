import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/settings/settings_providers.dart';

import '../../data/audioplayers_scene_audio_service.dart';
import '../../data/recorded_speech_service.dart';
import '../../data/tts_speech_service.dart';
import '../../data/video_player_intro_playback.dart';
import '../../domain/opening_seen_repository.dart';
import '../../domain/services/intro_video_playback.dart';
import '../../domain/services/scene_audio_service.dart';
import '../../domain/services/speech_service.dart';
import '../controllers/awakening_sky_controller.dart';

/// Text-to-speech for Lila. Override in tests.
final speechServiceProvider = Provider.autoDispose<SpeechService>((Ref ref) {
  double volume() => ref.read(appSettingsProvider).speechVolume;
  // Lila's recorded voice where a recording is bundled, the device voice
  // everywhere else.
  final RecordedSpeechService service = RecordedSpeechService(
    TtsSpeechService(volume: volume),
    volume: volume,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Ambient sound and effects. Override in tests.
final sceneAudioServiceProvider = Provider.autoDispose<SceneAudioService>((
  Ref ref,
) {
  final AudioplayersSceneAudioService service = AudioplayersSceneAudioService(
    ambienceVolume: () => ref.read(appSettingsProvider).ambienceVolume,
  );
  ref.listen<double>(
    appSettingsProvider.select((s) => s.ambienceVolume),
    (double? previous, double next) => service.refreshVolume(),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// State and timeline of the Awakening Sky scene.
final awakeningSkyControllerProvider =
    NotifierProvider.autoDispose<AwakeningSkyController, AwakeningSkyState>(
      AwakeningSkyController.new,
    );

/// The whole opening as one continuous film with its own sound: the newest
/// film, "Lilanın Renkli Dünyası" (see `OpeningFilmEdition.lilaWorld`).
/// Optional: without it the earlier film is tried, then the opening assembled
/// from the earlier clips. Override in tests.
final openingFilmPlaybackProvider = Provider.autoDispose<IntroVideoPlayback>((
  Ref ref,
) {
  final VideoPlayerIntroPlayback playback = VideoPlayerIntroPlayback(
    asset: 'assets/videos/opening_v2/opening_film_v2.mp4',
    volume: () => ref.read(appSettingsProvider).speechVolume,
  );
  ref.onDispose(playback.dispose);
  return playback;
});

/// The earlier opening film (see `OpeningFilmEdition.classic`), kept as the
/// fallback of the newest one. Override in tests.
final classicOpeningFilmPlaybackProvider =
    Provider.autoDispose<IntroVideoPlayback>((Ref ref) {
      final VideoPlayerIntroPlayback playback = VideoPlayerIntroPlayback(
        asset: 'assets/videos/opening/opening_film.mp4',
        volume: () => ref.read(appSettingsProvider).speechVolume,
      );
      ref.onDispose(playback.dispose);
      return playback;
    });

/// The talking part of the opening (Lila greets the child and invites the
/// touch), with her own voice. Optional: without the film the opening speaks
/// with the recorded or device voice as before. Override in tests.
final talkVideoPlaybackProvider = Provider.autoDispose<IntroVideoPlayback>((
  Ref ref,
) {
  final VideoPlayerIntroPlayback playback = VideoPlayerIntroPlayback(
    asset: 'assets/videos/opening/opening_talk.mp4',
    volume: () => ref.read(appSettingsProvider).speechVolume,
  );
  ref.onDispose(playback.dispose);
  return playback;
});

/// The filmed opening video. Override in tests.
final introVideoPlaybackProvider = Provider.autoDispose<IntroVideoPlayback>((
  Ref ref,
) {
  final VideoPlayerIntroPlayback playback = VideoPlayerIntroPlayback();
  ref.onDispose(playback.dispose);
  return playback;
});

/// Whether the opening film was watched to the end before (a skip is offered
/// only then). Remembered for this run only until `main` supplies the
/// device store, like the app's other repositories.
final openingSeenRepositoryProvider = Provider<OpeningSeenRepository>(
  (Ref ref) => InMemoryOpeningSeenRepository(),
);
