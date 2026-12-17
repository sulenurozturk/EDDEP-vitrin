import 'package:eddep/app/router/app_router.dart';
import 'package:eddep/app/router/app_routes.dart';
import 'package:eddep/features/awakening_sky/presentation/awakening_cinema_screen.dart';
import 'package:eddep/features/awakening_sky/presentation/providers/awakening_sky_providers.dart';
import 'package:eddep/features/story_world/data/shared_preferences_story_memory_repository.dart';
import 'package:eddep/features/story_world/domain/story_scripts.dart';
import 'package:eddep/features/story_world/domain/story_world.dart';
import 'package:eddep/features/story_world/presentation/providers/story_providers.dart';
import 'package:eddep/features/story_world/presentation/screens/story_map_screen.dart';
import 'package:eddep/features/story_world/presentation/screens/story_player_screen.dart';
import 'package:eddep/features/story_world/presentation/state/story_player_state.dart';
import 'package:eddep/features/story_world/presentation/screens/world_page_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fake_intro_video.dart';
import '../../support/fake_story_audio.dart';
import '../../support/scene_fakes.dart';

class _App {
  _App(this.router, this.speech, this.audio, this.repository);

  final GoRouter router;
  final FakeSpeech speech;
  final FakeAudio audio;
  final InMemoryStoryMemoryRepository repository;
}

Future<_App> _pump(
  WidgetTester tester, {
  String location = AppRoutes.map,
  Set<StoryId> earned = const <StoryId>{},
  Size size = const Size(540, 960),
  FakeIntroVideo? journey,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = createAppRouter(initialLocation: location);
  final FakeSpeech speech = FakeSpeech();
  final FakeAudio audio = FakeAudio();
  final InMemoryStoryMemoryRepository repository =
      InMemoryStoryMemoryRepository(earned);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        speechServiceProvider.overrideWithValue(speech),
        sceneAudioServiceProvider.overrideWithValue(audio),
        storyAudioServiceProvider.overrideWithValue(FakeStoryAudio()),
        storyMemoryRepositoryProvider.overrideWithValue(repository),
        introVideoPlaybackProvider.overrideWithValue(FakeIntroVideo()),
        openingFilmPlaybackProvider.overrideWithValue(
          FakeIntroVideo(canPlay: false),
        ),
        classicOpeningFilmPlaybackProvider.overrideWithValue(
          FakeIntroVideo(canPlay: false),
        ),
        talkVideoPlaybackProvider.overrideWithValue(
          FakeIntroVideo(canPlay: false),
        ),
        // Without a journey film the earlier painted map is shown.
        journeyVideoPlaybackProvider.overrideWithValue(
          journey ?? FakeIntroVideo(canPlay: false),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pump();
  return _App(router, speech, audio, repository);
}

Future<void> _advance(WidgetTester tester, Duration total) async {
  const Duration step = Duration(milliseconds: 100);
  for (Duration t = Duration.zero; t < total; t += step) {
    await tester.pump(step);
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('the map shows four open worlds and Lila introduces them', (
    tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _App app = await _pump(tester);

    for (final StoryWorld world in StoryWorld.values) {
      expect(
        find.bySemanticsLabel(world.title),
        findsOneWidget,
        reason: world.name,
      );
      final Rect area = tester.getRect(find.bySemanticsLabel(world.title));
      expect(area.shortestSide, greaterThan(120), reason: 'a big touch area');
    }

    await _advance(tester, const Duration(seconds: 3));
    expect(app.speech.lines, <String>[
      'Vay! Çiçeğimiz bizi yeni dünyalara getirdi.',
      'Doğayı keşfedebilir, arkadaşlarımıza iyilik yapabilir, soframıza teşekkür edebilir ya da huzurlu bahçemizi ziyaret edebiliriz.',
      'Hangisine birlikte gidelim?',
    ]);

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('the four islands do not overlap, in portrait and landscape', (
    tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    for (final Size size in const <Size>[
      Size(540, 960),
      Size(1100, 620),
      Size(390, 844),
    ]) {
      await _pump(tester, size: size);
      final List<Rect> areas = <Rect>[
        for (final StoryWorld w in StoryWorld.values)
          tester.getRect(find.bySemanticsLabel(w.title)),
      ];
      for (int i = 0; i < areas.length; i++) {
        expect(Offset.zero & size, isNot(equals(areas[i])));
        expect(areas[i].left, greaterThanOrEqualTo(-0.5));
        expect(areas[i].right, lessThanOrEqualTo(size.width + 0.5));
        for (int j = i + 1; j < areas.length; j++) {
          expect(areas[i].overlaps(areas[j]), isFalse, reason: '$size $i/$j');
        }
      }
      await _unmount(tester);
    }
    semantics.dispose();
  });

  testWidgets(
    'touching an island opens that world; three doors; back to the map',
    (tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final _App app = await _pump(tester);
      await _advance(tester, const Duration(seconds: 1));

      await tester.tap(find.bySemanticsLabel(StoryWorld.prayerGarden.title));
      await _advance(tester, const Duration(seconds: 2));
      expect(find.byType(WorldPageScreen), findsOneWidget);
      expect(
        app.speech.stops,
        greaterThan(0),
        reason: 'the intro was interrupted',
      );
      for (final String door in <String>[
        'Ezanı dinleyelim',
        'Abdest almayı öğrenelim',
        'Lila namaz kılıyor',
      ]) {
        expect(find.bySemanticsLabel(door), findsOneWidget);
        expect(
          tester.getRect(find.bySemanticsLabel(door)).shortestSide,
          greaterThan(150),
        );
      }

      // Home returns to the map; the map asks again.
      await tester.tap(find.bySemanticsLabel('Haritaya dön'));
      await _advance(tester, const Duration(seconds: 3));
      expect(find.byType(StoryMapScreen), findsOneWidget);
      expect(app.router.state.uri.path, AppRoutes.map);

      await _unmount(tester);
      semantics.dispose();
    },
  );

  testWidgets('the picnic island plays its game at once, with no doors', (
    tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _pump(tester);
    await _advance(tester, const Duration(seconds: 1));

    await tester.tap(find.bySemanticsLabel(StoryWorld.dailyBeauties.title));
    await _advance(tester, const Duration(seconds: 2));
    expect(find.byType(StoryPlayerScreen), findsOneWidget);
    expect(find.byType(WorldPageScreen), findsNothing);

    await tester.tap(find.bySemanticsLabel('Geri dön'));
    await _advance(tester, const Duration(seconds: 2));
    expect(find.byType(StoryMapScreen), findsOneWidget);
    expect(find.byType(StoryPlayerScreen), findsNothing);
    expect(find.byType(WorldPageScreen), findsNothing);

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('every world page has its own three doors', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final Map<StoryWorld, List<String>> doors = <StoryWorld, List<String>>{
      StoryWorld.discoverBeauty: <String>['Tohum ve çiçek', 'Kuş', 'Kelebek'],
      StoryWorld.kindness: <String>[
        'Yardım etmek',
        'Uçurtma ve sırayla oynamak',
        'Arkadaşını dinlemek',
      ],
      StoryWorld.dailyBeauties: <String>[
        'Sofrayı hazırlamak',
        'Meyveleri paylaşmak',
        'Piknik sonrası toplamak',
      ],
      StoryWorld.prayerGarden: <String>[
        'Ezanı dinleyelim',
        'Abdest almayı öğrenelim',
        'Lila namaz kılıyor',
      ],
    };
    for (final StoryWorld world in StoryWorld.values) {
      await _pump(tester, location: AppRoutes.worldPage(world));
      await _advance(tester, const Duration(seconds: 1));
      for (final String door in doors[world]!) {
        expect(
          find.bySemanticsLabel(door),
          findsOneWidget,
          reason: '${world.name}: $door',
        );
      }
      await _unmount(tester);
    }
    semantics.dispose();
  });

  testWidgets(
    'a door opens its story and going back returns to the world page',
    (tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final _App app = await _pump(
        tester,
        location: AppRoutes.worldPage(StoryWorld.prayerGarden),
      );
      await _advance(tester, const Duration(seconds: 1));

      await tester.tap(find.bySemanticsLabel('Lila namaz kılıyor'));
      await _advance(tester, const Duration(seconds: 2));
      expect(find.byType(StoryPlayerScreen), findsOneWidget);
      expect(app.router.state.uri.path, '/map/world/prayerGarden/story/prayer');

      await tester.tap(find.bySemanticsLabel('Geri dön'));
      await _advance(tester, const Duration(seconds: 2));
      expect(find.byType(WorldPageScreen), findsOneWidget);
      expect(find.byType(StoryPlayerScreen), findsNothing);

      await _unmount(tester);
      semantics.dispose();
    },
  );

  testWidgets('touching a door twice quickly opens its story only once', (
    tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _pump(
      tester,
      location: AppRoutes.worldPage(StoryWorld.prayerGarden),
    );
    await _advance(tester, const Duration(seconds: 1));

    await tester.tap(find.bySemanticsLabel('Lila namaz kılıyor'));
    await tester.tap(find.bySemanticsLabel('Lila namaz kılıyor'));
    await _advance(tester, const Duration(seconds: 2));
    expect(find.byType(StoryPlayerScreen), findsOneWidget);

    // One step back is enough to reach the world page again.
    await tester.tap(find.bySemanticsLabel('Geri dön'));
    await _advance(tester, const Duration(seconds: 2));
    expect(find.byType(WorldPageScreen), findsOneWidget);
    expect(find.byType(StoryPlayerScreen), findsNothing);

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('a door can start a later chapter', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _App app = await _pump(
      tester,
      location: AppRoutes.worldPage(StoryWorld.dailyBeauties),
    );
    await _advance(tester, const Duration(seconds: 1));
    await tester.tap(find.bySemanticsLabel('Piknik sonrası toplamak'));
    await _advance(tester, const Duration(seconds: 2));
    expect(app.router.state.uri.toString(), contains('chapter=2'));
    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('a chapter outside the story opens a real chapter, not a crash', (
    tester,
  ) async {
    final int last = StoryScripts.of(StoryId.picnic).chapters.length - 1;
    for (final (String chapter, int expected) in <(String, int)>[
      ('99', last),
      ('-1', 0),
      ('abc', 0),
    ]) {
      final String location = AppRoutes.storyLocation(
        const StoryRun(StoryId.picnic),
      ).replaceFirst('chapter=0', 'chapter=$chapter');
      await _pump(tester, location: location);
      await _advance(tester, const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull, reason: 'chapter=$chapter');
      expect(
        tester.widget<StoryPlayerScreen>(find.byType(StoryPlayerScreen)).run,
        StoryRun(StoryId.picnic, chapter: expected),
        reason: 'chapter=$chapter',
      );
      await _unmount(tester);
    }
  });

  testWidgets('earned memories appear on the map and stay after reopening', (
    tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _pump(tester, earned: <StoryId>{StoryId.kite, StoryId.ezan});
    await _advance(tester, const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Anı: Uçurtma'), findsOneWidget);
    expect(find.bySemanticsLabel('Anı: Ezanı Dinleyelim'), findsOneWidget);
    expect(find.bySemanticsLabel('Anı: Piknik'), findsNothing);
    await _unmount(tester);

    // A new launch reads the same store.
    final _App second = await _pump(
      tester,
      earned: <StoryId>{StoryId.kite, StoryId.ezan},
    );
    await _advance(tester, const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Anı: Uçurtma'), findsOneWidget);
    expect(second.repository.load(), <StoryId>{StoryId.kite, StoryId.ezan});
    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('touching the flower in the opening leads to the map', (
    tester,
  ) async {
    final _App app = await _pump(tester, location: AppRoutes.opening);
    expect(find.byType(AwakeningCinemaScreen), findsOneWidget);
    await _advance(tester, const Duration(seconds: 16));

    await tester.tapAt(const Offset(430, 560));
    await _advance(tester, const Duration(seconds: 7));

    expect(find.byType(StoryMapScreen), findsOneWidget);
    expect(app.router.state.uri.path, AppRoutes.map);
    await _advance(tester, const Duration(seconds: 3));
    expect(
      app.speech.lines,
      contains('Vay! Çiçeğimiz bizi yeni dünyalara getirdi.'),
    );
    await _unmount(tester);
  });

  testWidgets('a finger scrolls up through the six islands in the sky', (
    tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _App app = await _pump(tester);
    await _advance(tester, const Duration(seconds: 1));

    final Finder lowest = find.bySemanticsLabel('Yıldız adası');
    final Finder highest = find.bySemanticsLabel('Güneş ve gezegenler adası');
    expect(tester.getRect(lowest).bottom, lessThan(0), reason: 'above');

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 500));
    await _advance(tester, const Duration(seconds: 1));
    expect(tester.getRect(lowest).center.dy, greaterThan(0));

    // Its stories do not exist yet: the island hops and the child stays.
    await tester.tap(lowest);
    await _advance(tester, const Duration(seconds: 1));
    expect(app.router.state.uri.path, AppRoutes.map);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, 4000),
    );
    await _advance(tester, const Duration(seconds: 2));
    expect(tester.getRect(highest).top, greaterThanOrEqualTo(0));

    await _unmount(tester);
    semantics.dispose();
  });

  testWidgets('leaving the map silences Lila', (tester) async {
    final _App app = await _pump(tester);
    await _advance(tester, const Duration(milliseconds: 1500));
    await _unmount(tester);
    expect(app.speech.stops, greaterThan(0));
    final int lines = app.speech.lines.length;
    await tester.pump(const Duration(seconds: 30));
    expect(app.speech.lines, hasLength(lines));
  });
}
