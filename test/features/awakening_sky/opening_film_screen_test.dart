import 'dart:async';

import 'package:eddep/features/awakening_sky/domain/opening_seen_repository.dart';
import 'package:eddep/features/awakening_sky/presentation/awakening_cinema_screen.dart';
import 'package:eddep/features/awakening_sky/presentation/opening_film_screen.dart';
import 'package:eddep/features/awakening_sky/presentation/providers/awakening_sky_providers.dart';
import 'package:eddep/features/story_world/data/shared_preferences_story_memory_repository.dart';
import 'package:eddep/features/story_world/presentation/providers/story_providers.dart';
import 'package:eddep/features/story_world/presentation/screens/story_map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_intro_video.dart';
import '../../support/fake_story_audio.dart';
import '../../support/scene_fakes.dart';

Widget _app(
  FakeIntroVideo film,
  FakeSpeech speech, {
  FakeIntroVideo? classicFilm,
  InMemoryOpeningSeenRepository? seen,
}) {
  return ProviderScope(
    overrides: [
      openingFilmPlaybackProvider.overrideWithValue(film),
      // The earlier film is only the fallback of the newest one.
      classicOpeningFilmPlaybackProvider.overrideWithValue(
        classicFilm ?? FakeIntroVideo(canPlay: false),
      ),
      // The earlier, assembled opening is only the fallback.
      introVideoPlaybackProvider.overrideWithValue(
        FakeIntroVideo(canPlay: false),
      ),
      talkVideoPlaybackProvider.overrideWithValue(
        FakeIntroVideo(canPlay: false),
      ),
      openingSeenRepositoryProvider.overrideWithValue(
        seen ?? InMemoryOpeningSeenRepository(),
      ),
      speechServiceProvider.overrideWithValue(speech),
      sceneAudioServiceProvider.overrideWithValue(FakeAudio()),
      storyAudioServiceProvider.overrideWithValue(FakeStoryAudio()),
      storyMemoryRepositoryProvider.overrideWithValue(
        InMemoryStoryMemoryRepository(),
      ),
    ],
    child: const MaterialApp(home: OpeningFilmScreen()),
  );
}

Future<void> _advance(WidgetTester tester, Duration total) async {
  const Duration step = Duration(milliseconds: 100);
  for (Duration t = Duration.zero; t < total; t += step) {
    await tester.pump(step);
  }
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

Finder get _skip => find.byKey(const ValueKey<String>('skip_opening'));

Finder get _flower => find.bySemanticsLabel('Büyük pembe çiçek');

void main() {
  testWidgets('one film: it rests at the invitation and goes on at the touch', (
    tester,
  ) async {
    _size(tester, const Size(540, 960));
    final SemanticsHandle semantics = tester.ensureSemantics();
    final FakeIntroVideo film = FakeIntroVideo();
    final FakeSpeech speech = FakeSpeech();
    await tester.pumpWidget(_app(film, speech));
    await _advance(tester, const Duration(seconds: 1));

    // The film plays to the invitation by itself; nothing else is added: no
    // narration, no sound of the app, no second film.
    expect(film.calls, <String>['prepare', 'playUntil:17958']);
    expect(speech.lines, isEmpty);
    expect(find.byType(StoryMapScreen), findsNothing);

    // The touch resumes the same film from where it rests (no seek needed).
    await tester.tap(_flower);
    await _advance(tester, const Duration(milliseconds: 200));
    expect(film.calls.last, 'segment:17958-300000');

    // The film ends on the map picture; the live map takes over.
    await _advance(tester, const Duration(milliseconds: 500));
    expect(find.byType(StoryMapScreen), findsOneWidget);

    // The film itself introduced the worlds: the map does not say it again.
    await _advance(tester, const Duration(seconds: 4));
    expect(speech.lines, isEmpty);

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('the first launch offers no skip, and watching it to the end '
      'is remembered and releases the film under the map', (tester) async {
    _size(tester, const Size(540, 960));
    final FakeIntroVideo film = FakeIntroVideo();
    final InMemoryOpeningSeenRepository seen = InMemoryOpeningSeenRepository();
    await tester.pumpWidget(_app(film, FakeSpeech(), seen: seen));
    await _advance(tester, const Duration(seconds: 1));

    expect(_skip, findsNothing);
    expect(film.disposed, isFalse);

    await tester.tapAt(const Offset(80, 640));
    await _advance(tester, const Duration(seconds: 1));
    expect(find.byType(StoryMapScreen), findsOneWidget);
    expect(await seen.hasSeenOpening(), isTrue);
    // The map is up: the film's decoder is let go.
    expect(film.disposed, isTrue);

    await _unmount(tester);
  });

  testWidgets('a later launch shows a skip that goes straight to the map', (
    tester,
  ) async {
    _size(tester, const Size(540, 960));
    final SemanticsHandle semantics = tester.ensureSemantics();
    final FakeIntroVideo film = FakeIntroVideo();
    await tester.pumpWidget(
      _app(
        film,
        FakeSpeech(),
        seen: InMemoryOpeningSeenRepository(seen: true),
      ),
    );
    await _advance(tester, const Duration(seconds: 1));

    expect(_skip, findsOneWidget);
    expect(find.bySemanticsLabel('Geç'), findsOneWidget);
    expect(find.byType(StoryMapScreen), findsNothing);

    await tester.tap(_skip);
    await _advance(tester, const Duration(milliseconds: 500));
    expect(find.byType(StoryMapScreen), findsOneWidget);
    expect(_skip, findsNothing);
    expect(film.disposed, isTrue);

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('the flower ignores touches until the film has asked', (
    tester,
  ) async {
    _size(tester, const Size(540, 960));
    final FakeIntroVideo film = _NeverAsks();
    await tester.pumpWidget(_app(film, FakeSpeech()));
    await _advance(tester, const Duration(seconds: 1));

    await tester.tapAt(const Offset(80, 640));
    await tester.pump();
    expect(film.calls.where((String c) => c.startsWith('segment')), isEmpty);

    await _unmount(tester);
  });

  testWidgets('a second touch does not play the film twice', (tester) async {
    _size(tester, const Size(540, 960));
    final FakeIntroVideo film = FakeIntroVideo();
    await tester.pumpWidget(_app(film, FakeSpeech()));
    await _advance(tester, const Duration(seconds: 1));

    await tester.tapAt(const Offset(80, 640));
    await tester.tapAt(const Offset(80, 640));
    await _advance(tester, const Duration(milliseconds: 600));
    expect(
      film.calls.where((String c) => c.startsWith('segment')),
      hasLength(1),
    );

    await _unmount(tester);
  });

  testWidgets('without the newest film the earlier film plays, with its own '
      'invitation and map picture', (tester) async {
    _size(tester, const Size(540, 960));
    final SemanticsHandle semantics = tester.ensureSemantics();
    final FakeIntroVideo classic = FakeIntroVideo();
    await tester.pumpWidget(
      _app(FakeIntroVideo(canPlay: false), FakeSpeech(), classicFilm: classic),
    );
    await _advance(tester, const Duration(seconds: 1));

    expect(classic.calls, <String>['prepare', 'playUntil:14875']);
    expect(find.byType(AwakeningCinemaScreen), findsNothing);

    await tester.tap(_flower);
    await _advance(tester, const Duration(milliseconds: 700));
    expect(classic.calls.last, 'segment:14875-300000');
    expect(find.byType(StoryMapScreen), findsOneWidget);

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('without the film the assembled opening is shown', (
    tester,
  ) async {
    _size(tester, const Size(540, 960));
    await tester.pumpWidget(_app(FakeIntroVideo(canPlay: false), FakeSpeech()));
    await _advance(tester, const Duration(milliseconds: 500));

    expect(find.byType(AwakeningCinemaScreen), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('reduced motion goes straight to the map', (tester) async {
    _size(tester, const Size(540, 960));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final FakeIntroVideo film = FakeIntroVideo();
    await tester.pumpWidget(_app(film, FakeSpeech()));
    await _advance(tester, const Duration(milliseconds: 500));

    expect(find.byType(StoryMapScreen), findsOneWidget);
    expect(film.calls.where((String c) => c.startsWith('playUntil')), isEmpty);

    await _unmount(tester);
  });
}

/// A film that has not reached the invitation yet.
class _NeverAsks extends FakeIntroVideo {
  @override
  Future<void> playUntil(Duration until) async {
    await super.playUntil(until);
    await Completer<void>().future;
  }
}
