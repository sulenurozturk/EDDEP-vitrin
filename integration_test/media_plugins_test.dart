// Runs the app's real media and notification services on a device or
// emulator, with the real plugins underneath (no fakes):
//
//   flutter test integration_test
//
// The repository ships without the game's sounds and films, so the media
// these tests play are generated first (see .github/workflows/integration.yml):
//
//   assets/audio/integration_tone.wav              a 4 s tone
//   assets/videos/seed_story/integration_clip.mp4  a 4 s film with sound
//   assets/videos/seed_story/seed_journey.mp4      an 8 s film (the seed story's)
//
// The services swallow plugin errors by design (a failed sound must never stop
// a child's story), so the tests look at what really happened: how long a
// sound took, and what the notification system holds.

import 'dart:async';

import 'package:eddep/features/awakening_sky/data/tts_speech_service.dart';
import 'package:eddep/features/parent_area/data/flutter_local_notification_service.dart';
import 'package:eddep/features/parent_area/domain/notification_content.dart';
import 'package:eddep/features/story_world/data/audioplayers_story_audio_service.dart';
import 'package:eddep/features/story_world/data/video_player_story_clip_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const String tone = 'integration_tone';
const Duration toneLength = Duration(seconds: 4);
const String clip = 'integration_clip';
const Duration clipLength = Duration(seconds: 4);

/// The notification id the app uses for its single story notification.
const int storyNotification = 7001;

/// Waits for [future] while measuring how long it took.
Future<(T, Duration)> timed<T>(Future<T> future) async {
  final Stopwatch watch = Stopwatch()..start();
  final T value = await future;
  return (value, watch.elapsed);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('songs (audioplayers)', () {
    late AudioplayersStoryAudioService songs;

    setUp(() => songs = AudioplayersStoryAudioService());
    tearDown(() => songs.dispose());

    testWidgets('a bundled song is found and plays to its end', (_) async {
      expect(await songs.isAvailable(tone), isTrue);
      final (bool finished, Duration took) = await timed(
        songs.playToEnd(tone, maxDuration: const Duration(seconds: 30)),
      );
      expect(finished, isTrue);
      expect(took, greaterThan(toneLength - const Duration(seconds: 1)));
      expect(took, lessThan(const Duration(seconds: 20)));
    });

    testWidgets('a song that is not bundled is reported, not played', (
      _,
    ) async {
      expect(await songs.isAvailable('not_bundled'), isFalse);
      expect(await songs.playToEnd('not_bundled'), isFalse);
    });

    testWidgets('stop ends a song at once', (_) async {
      final Future<(bool, Duration)> playing = timed(songs.playToEnd(tone));
      await Future<void>.delayed(const Duration(seconds: 1));
      await songs.stop();
      final (bool finished, Duration took) = await playing;
      expect(finished, isFalse);
      expect(took, lessThan(toneLength));
    });

    testWidgets('a held song waits, then plays on to its end', (_) async {
      bool? finished;
      final Stopwatch watch = Stopwatch()..start();
      unawaited(songs.playToEnd(tone).then((bool f) => finished = f));
      await Future<void>.delayed(const Duration(seconds: 1));

      await songs.pause();
      // Held for longer than the whole song: it must still be waiting.
      await Future<void>.delayed(toneLength + const Duration(seconds: 2));
      expect(finished, isNull);

      await songs.resume();
      final DateTime deadline = DateTime.now().add(const Duration(seconds: 20));
      while (finished == null && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(finished, isTrue);
      // About 1 s before the hold, the rest after it: the hold was not skipped.
      expect(watch.elapsed, greaterThan(toneLength * 2));
    });
  });

  group('film clips (video_player)', () {
    late VideoPlayerStoryClipService clips;

    Future<void> show(WidgetTester tester) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(width: 320, height: 240, child: clips.buildView()),
      ),
    );

    setUp(() => clips = VideoPlayerStoryClipService());
    tearDown(() => clips.dispose());

    testWidgets('a whole-file clip plays to its end', (tester) async {
      await show(tester);
      final (bool finished, Duration took) = await timed(clips.play(clip));
      expect(finished, isTrue);
      expect(took, greaterThan(clipLength - const Duration(seconds: 1)));
      expect(took, lessThan(const Duration(seconds: 30)));
    });

    testWidgets('a clip cut from a longer film stops at its own end', (
      tester,
    ) async {
      // 'walk' is 2.0 s to 6.4 s of the 8 s seed film.
      await show(tester);
      final (bool finished, Duration took) = await timed(clips.play('walk'));
      expect(finished, isTrue);
      expect(took, greaterThan(const Duration(seconds: 3)));
      expect(took, lessThan(const Duration(seconds: 30)));
    });

    testWidgets('a clip that is not bundled is skipped', (tester) async {
      await show(tester);
      expect(await clips.play('not_bundled'), isFalse);
    });

    testWidgets('a held clip waits, then plays on to its end', (tester) async {
      await show(tester);
      bool? finished;
      final Stopwatch watch = Stopwatch()..start();
      unawaited(clips.play(clip).then((bool f) => finished = f));
      // Give the film time to load and start.
      await Future<void>.delayed(const Duration(seconds: 2));

      await clips.pause();
      await Future<void>.delayed(clipLength + const Duration(seconds: 2));
      expect(finished, isNull);

      await clips.resume();
      final DateTime deadline = DateTime.now().add(const Duration(seconds: 30));
      while (finished == null && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(finished, isTrue);
      expect(watch.elapsed, greaterThan(clipLength * 2));
    });
  });

  group('parent notifications (flutter_local_notifications)', () {
    final FlutterLocalNotificationsPlugin system =
        FlutterLocalNotificationsPlugin();
    final FlutterLocalNotificationService notifications =
        FlutterLocalNotificationService();
    const NotificationContent news = NotificationContent(
      title: 'Bugün bir hikâye tamamlandı',
      body: 'Uçurtma hikâyesi bitti.',
    );

    tearDown(() => notifications.cancelScheduled());

    testWidgets('a notification shown now appears in the notification shade', (
      _,
    ) async {
      await notifications.showNow(news);
      final List<ActiveNotification> shown = await system
          .getActiveNotifications();
      expect(
        shown.where((ActiveNotification n) => n.id == storyNotification),
        isNotEmpty,
      );
      expect(
        shown.firstWhere((n) => n.id == storyNotification).title,
        news.title,
      );
    });

    testWidgets(
      'a scheduled notification waits with the system, and is withdrawn',
      (_) async {
        await notifications.schedule(
          DateTime.now().add(const Duration(hours: 1)),
          news,
        );
        List<PendingNotificationRequest> pending = await system
            .pendingNotificationRequests();
        expect(pending.map((PendingNotificationRequest p) => p.id), <int>[
          storyNotification,
        ]);
        expect(pending.single.title, news.title);

        await notifications.cancelScheduled();
        pending = await system.pendingNotificationRequests();
        expect(pending, isEmpty);
      },
    );
  });

  group("Lila's voice (flutter_tts)", () {
    testWidgets('a sentence ends one way or another, and stop is safe', (
      _,
    ) async {
      final TtsSpeechService voice = TtsSpeechService();
      // An emulator may have no Turkish voice: then speak() declines (false).
      // Either way it must come back, never hang a story.
      final bool spoke = await voice
          .speak('Merhaba, ben Lila.')
          .timeout(const Duration(seconds: 30));
      expect(spoke, isA<bool>());
      await voice.stop();
      await voice.dispose();
    });
  });
}
