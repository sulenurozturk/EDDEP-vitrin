import 'dart:async';

import 'package:eddep/features/awakening_sky/presentation/providers/awakening_sky_providers.dart';
import 'package:eddep/features/story_world/data/preferences_story_history_repository.dart';
import 'package:eddep/features/story_world/data/shared_preferences_story_memory_repository.dart';
import 'package:eddep/features/story_world/domain/story_completion.dart';
import 'package:eddep/features/story_world/domain/story_world.dart';
import 'package:eddep/features/story_world/presentation/controllers/story_player_controller.dart';
import 'package:eddep/features/story_world/presentation/providers/story_providers.dart';
import 'package:eddep/features/story_world/presentation/screens/story_player_screen.dart';
import 'package:eddep/features/story_world/presentation/state/story_player_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_story_audio.dart';
import '../../support/fake_story_clips.dart';
import '../../support/scene_fakes.dart';

class _Harness {
  _Harness({
    required this.tester,
    required this.run,
    required this.speech,
    required this.audio,
    required this.recordings,
    required this.repository,
  });

  final WidgetTester tester;
  final StoryRun run;
  final FakeSpeech speech;
  final FakeAudio audio;
  final FakeStoryAudio recordings;
  final InMemoryStoryMemoryRepository repository;

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(StoryPlayerScreen)));

  StoryPlayerState get state => container.read(storyPlayerProvider(run));
  StoryPlayerController get controller =>
      container.read(storyPlayerProvider(run).notifier);
  Set<StoryId> get memories => container.read(storyMemoryProvider);

  /// Advances time in frames until [condition] holds (or fails the test).
  Future<void> until(bool Function() condition, {int maxSeconds = 240}) async {
    for (int i = 0; i < maxSeconds * 10; i++) {
      if (condition()) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail(
      'Timed out waiting for the story. Scene: ${state.scene}, dock: ${state.dock?.id}',
    );
  }

  Future<void> waitForDock(String id) =>
      until(() => state.dock?.id == id && state.dock!.enabled);

  /// Touches [option] once the invitation [ask] is open and ready.
  Future<void> touch(String ask, String option) async {
    await waitForDock(ask);
    controller.pick(option);
    await tester.pump();
  }
}

Future<_Harness> _open(
  WidgetTester tester,
  StoryRun run, {
  FakeSpeech? speech,
  FakeStoryAudio? recordings,
  FakeStoryClips? clips,
  Set<StoryId> earned = const <StoryId>{},
}) async {
  tester.view.physicalSize = const Size(540, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final FakeSpeech voice = speech ?? FakeSpeech();
  final FakeAudio audio = FakeAudio();
  final FakeStoryAudio stories = recordings ?? FakeStoryAudio();
  final InMemoryStoryMemoryRepository repository =
      InMemoryStoryMemoryRepository(earned);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        speechServiceProvider.overrideWithValue(voice),
        sceneAudioServiceProvider.overrideWithValue(audio),
        storyAudioServiceProvider.overrideWithValue(stories),
        storyClipServiceProvider.overrideWithValue(clips ?? FakeStoryClips()),
        storyMemoryRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp(home: StoryPlayerScreen(run: run)),
    ),
  );
  await tester.pump();
  return _Harness(
    tester: tester,
    run: run,
    speech: voice,
    audio: audio,
    recordings: stories,
    repository: repository,
  );
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

/// A voice that always fails, like a broken text-to-speech engine.
/// A voice whose sentences go on until the test releases them or they are
/// stopped, like a real voice reading a long sentence.
class _HeldSpeech extends FakeSpeech {
  Completer<bool>? sentence;

  @override
  Future<bool> speak(String text, {double pitch = 1.1}) {
    lines.add(text);
    pitches.add(pitch);
    final Completer<bool> spoken = sentence = Completer<bool>();
    return spoken.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    final Completer<bool>? spoken = sentence;
    if (spoken != null && !spoken.isCompleted) spoken.complete(false);
  }
}

class _BrokenSpeech extends FakeSpeech {
  @override
  Future<bool> speak(String text, {double pitch = 1.1}) async {
    throw StateError('voice is broken');
  }
}

/// A memory store whose save finishes only when the test says so.
class _SlowMemoryRepository extends InMemoryStoryMemoryRepository {
  final Completer<void> release = Completer<void>();

  @override
  Future<void> save(Set<StoryId> memories) async {
    await release.future;
    await super.save(memories);
  }
}

void main() {
  const StoryRun seed = StoryRun(StoryId.seedAndFlower);

  testWidgets('seed story: soil, cloud, sun and a flower lead to the memory', (
    tester,
  ) async {
    final _Harness h = await _open(tester, seed);

    await h.touch('home', 'soil');
    await h.touch('rain', 'cloud');
    await h.touch('sun', 'sun');
    await h.until(() => h.state.done.contains('bloom'));
    expect(
      h.state.done,
      containsAll(<String>['settled', 'rain', 'sprout', 'sun', 'bud', 'bloom']),
    );

    await h.touch('flower', 'yellow');
    await h.until(() => h.state.finished);

    expect(h.state.choices['flower'], 'yellow');
    expect(h.speech.lines, contains('Ne güzel bir çiçek buldu!'));
    expect(h.speech.lines.last, 'Benimle keşfettiğin için teşekkürler!');
    expect(h.memories, contains(StoryId.seedAndFlower));
    expect(h.repository.load(), contains(StoryId.seedAndFlower));

    await _unmount(tester);
  });

  testWidgets(
    'seed story: the leaf or the stone is never wrong, the soil just glows',
    (tester) async {
      final _Harness h = await _open(tester, seed);

      await h.touch('home', 'stone');
      await h.waitForDock('soilAgain');
      expect(h.state.dock!.hintOption, 'soil');
      expect(
        h.speech.lines,
        contains(
          'Burası da güzel görünüyor. Tohumun büyümesi için yumuşacık toprağı bulalım mı?',
        ),
      );
      expect(h.state.done, isNot(contains('settled')));

      await h.touch('soilAgain', 'soil');
      await h.waitForDock('rain');
      expect(h.state.done, contains('settled'));

      await _unmount(tester);
    },
  );

  testWidgets('an error in the voice still ends the story the normal way', (
    tester,
  ) async {
    final _Harness h = await _open(tester, seed, speech: _BrokenSpeech());

    await h.until(() => h.state.finished);

    expect(h.state.dock, isNull);
    expect(h.state.isSpeaking, isFalse);
    expect(h.memories, contains(StoryId.seedAndFlower));

    await _unmount(tester);
  });

  testWidgets('leaving while the memory is being saved still keeps it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final _SlowMemoryRepository memories = _SlowMemoryRepository();
    final InMemoryStoryHistoryRepository history =
        InMemoryStoryHistoryRepository();
    final ValueNotifier<bool> shown = ValueNotifier<bool>(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speechServiceProvider.overrideWithValue(_BrokenSpeech()),
          sceneAudioServiceProvider.overrideWithValue(FakeAudio()),
          storyAudioServiceProvider.overrideWithValue(FakeStoryAudio()),
          storyClipServiceProvider.overrideWithValue(FakeStoryClips()),
          storyMemoryRepositoryProvider.overrideWithValue(memories),
          storyHistoryRepositoryProvider.overrideWithValue(history),
        ],
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (BuildContext context, bool visible, Widget? child) =>
                visible ? StoryPlayerScreen(run: seed) : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump();
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(StoryPlayerScreen)),
    );
    for (int i = 0; i < 100; i++) {
      if (container.read(storyPlayerProvider(seed)).finished) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(container.read(storyPlayerProvider(seed)).finished, isTrue);

    // The child leaves while the save is still pending.
    shown.value = false;
    await tester.pump();
    memories.release.complete();
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(memories.load(), contains(StoryId.seedAndFlower));
    expect(
      history.load().map((StoryCompletion c) => c.story),
      <StoryId>[StoryId.seedAndFlower],
    );
  });

  testWidgets('while the app is paused Lila does not choose for the child', (
    tester,
  ) async {
    final _Harness h = await _open(tester, seed);
    await h.until(() => h.state.dock?.enabled ?? false);
    final String ask = h.state.dock!.id;

    h.controller.pause();
    await tester.pump(const Duration(minutes: 2));
    expect(h.state.dock?.id, ask);
    expect(h.state.dock!.used, isEmpty);
    expect(h.state.finished, isFalse);

    h.controller.resume();
    await h.until(
      () =>
          h.state.dock == null ||
          h.state.dock!.id != ask ||
          h.state.dock!.used.isNotEmpty,
    );

    await _unmount(tester);
  });

  testWidgets('while the app is away the call to prayer and the clip hold', (
    tester,
  ) async {
    final FakeStoryAudio recordings = FakeStoryAudio(
      available: <String>{'ezan'},
    );
    final FakeStoryClips clips = FakeStoryClips();
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.ezan),
      recordings: recordings,
      clips: clips,
    );
    await h.until(() => h.state.silent);

    h.controller.pause();
    await tester.pump();
    expect(recordings.pauses, 1);
    expect(clips.pauses, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(h.state.silent, isTrue, reason: 'the call is still under way');

    h.controller.resume();
    await tester.pump();
    expect(recordings.resumes, 1);
    expect(clips.resumes, 1);

    recordings.current!.complete();
    await h.until(() => !h.state.silent);
    await _unmount(tester);
  });

  testWidgets('a sentence cut by the app leaving is said again on return', (
    tester,
  ) async {
    final _HeldSpeech speech = _HeldSpeech();
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.ezan),
      speech: speech,
    );
    await h.until(() => speech.lines.isNotEmpty);
    final String first = speech.lines.single;

    h.controller.pause();
    await tester.pump();
    expect(speech.stops, greaterThan(0), reason: 'Lila falls silent at once');
    await tester.pump(const Duration(minutes: 1));
    expect(speech.lines, <String>[first], reason: 'nothing moves on meanwhile');

    h.controller.resume();
    await tester.pump();
    expect(speech.lines, <String>[first, first]);

    // The repeated sentence ends: the story carries on with the next one.
    speech.sentence!.complete(true);
    await h.until(() => speech.lines.length > 2);
    expect(speech.lines.last, isNot(first));
    await _unmount(tester);
  });

  testWidgets('seed story: without a choice Lila hints and carries on', (
    tester,
  ) async {
    final _Harness h = await _open(tester, seed);

    await h.until(() => h.state.finished, maxSeconds: 600);

    expect(
      h.speech.lines,
      contains('Bir çiçek seçip kelebeğe dinlenecek yer gösterebiliriz.'),
    );
    expect(h.memories, contains(StoryId.seedAndFlower));

    await _unmount(tester);
  });

  testWidgets('seed story: bundled film clips play, missing ones are skipped', (
    tester,
  ) async {
    final FakeStoryClips clips = FakeStoryClips(
      available: <String>{'walk', 'settle', 'rain'},
    );
    final _Harness h = await _open(tester, seed, clips: clips);

    await h.touch('home', 'soil');
    await h.touch('rain', 'cloud');
    await h.touch('sun', 'sun');
    await h.waitForDock('flower');

    expect(clips.played, <String>['walk', 'settle', 'rain']);
    expect(h.speech.lines, contains('Pıt pıt yağmur geldi!'));
    expect(h.state.filmShown, isTrue);

    await _unmount(tester);
  });

  testWidgets('seed song: each verse shows its own small movement', (
    tester,
  ) async {
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.seedAndFlower, chapter: 1),
    );
    final List<String> scenes = <String>[];
    h.container.listen<StoryPlayerState>(storyPlayerProvider(h.run), (
      StoryPlayerState? _,
      StoryPlayerState next,
    ) {
      if (scenes.isEmpty || scenes.last != next.scene) scenes.add(next.scene);
    });

    await h.touch('flower', 'pink');
    await h.until(() => h.state.finished);

    expect(
      scenes,
      containsAllInOrder(<String>[
        'songSeed',
        'songRain',
        'songSun',
        'songBloom',
        'songButterfly',
        'closing',
      ]),
    );

    await _unmount(tester);
  });

  testWidgets(
    'a wrong touch is never punished: Lila only points to the right place',
    (tester) async {
      final _Harness h = await _open(tester, const StoryRun(StoryId.ablution));

      await h.waitForDock('order');
      expect(h.state.dock!.used, isEmpty);
      h.controller.pick('face'); // not the first part
      await tester.pump(const Duration(milliseconds: 300));

      expect(h.state.dock!.used, isEmpty, reason: 'nothing was consumed');
      expect(h.state.dock!.hintOption, 'hands');
      expect(h.speech.lines, contains('Önce ellerimizle başlıyoruz.'));
      expect(h.audio.chimes, 0, reason: 'no reward and no error sound');
      expect(h.state.finished, isFalse);

      // The right touch simply continues.
      h.controller.pick('hands');
      await h.until(() => h.state.done.contains('hands'));
      expect(h.speech.lines, contains('Önce ellerimizi yıkıyoruz.'));

      await _unmount(tester);
    },
  );

  testWidgets(
    'ablution goes through all six parts in order and earns the drop',
    (tester) async {
      final _Harness h = await _open(tester, const StoryRun(StoryId.ablution));
      for (final String part in <String>[
        'hands',
        'mouthNose',
        'face',
        'arms',
        'head',
        'feet',
      ]) {
        await h.touch('order', part);
      }
      await h.until(() => h.state.finished);

      expect(h.memories, contains(StoryId.ablution));
      final List<String> lines = h.speech.lines;
      expect(
        lines.indexOf('Önce ellerimizi yıkıyoruz.'),
        lessThan(lines.indexOf('Yüzümüzü yıkıyoruz.')),
      );
      expect(
        lines.indexOf('Başımıza ıslak elle mesh ediyoruz.'),
        lessThan(lines.indexOf('Ayaklarımızı bileklerle birlikte yıkıyoruz.')),
      );

      await _unmount(tester);
    },
  );

  testWidgets(
    'kite story: helping Mina first or Efe first both lead to the game',
    (tester) async {
      final _Harness h = await _open(tester, const StoryRun(StoryId.kite));

      await h.touch('first', 'mina');
      await h.touch('pick', 'pickUp');
      await h.touch('string', 'knot1');
      await h.touch('string', 'knot2');
      await h.touch('string', 'knot3');
      expect(h.state.done, containsAll(<String>['minaHelped', 'efeHelped']));

      await h.touch('play', 'together');
      await h.until(() => h.state.finished);

      expect(h.state.choices['first'], 'mina');
      expect(h.memories, contains(StoryId.kite));

      await _unmount(tester);
    },
  );

  testWidgets('call to prayer: everything else falls silent while it plays', (
    tester,
  ) async {
    final FakeStoryAudio recordings = FakeStoryAudio(
      available: <String>{'ezan'},
    );
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.ezan),
      recordings: recordings,
    );

    await h.until(() => h.state.silent);
    final int spoken = h.speech.lines.length;
    expect(h.speech.lines.last, contains('Ezan okunuyor'));
    expect(h.audio.stops, greaterThan(0), reason: 'the ambience stopped');
    expect(recordings.played, <String>['ezan']);
    expect(h.state.dock, isNull, reason: 'no touch task during the call');
    expect(h.state.singing, isFalse);

    // Ten silent seconds later Lila still has not spoken.
    await tester.pump(const Duration(seconds: 10));
    expect(h.speech.lines, hasLength(spoken));
    expect(h.state.silent, isTrue);

    // When the call ends the friends talk again.
    recordings.current!.complete();
    await h.until(() => !h.state.silent);
    await h.until(
      () => h.speech.lines.contains(
        'Evet, namaz vaktinin geldiğini haber veriyor.',
      ),
    );

    await _unmount(tester);
  });

  testWidgets(
    'without a bundled recording the call is a quiet rest, never a fake',
    (tester) async {
      final _Harness h = await _open(tester, const StoryRun(StoryId.ezan));

      await h.until(() => h.state.silent);
      final int spoken = h.speech.lines.length;
      expect(h.recordings.played, isEmpty);
      await tester.pump(const Duration(seconds: 10));
      expect(h.speech.lines, hasLength(spoken));
      await h.until(() => !h.state.silent);

      // The corner can then be prepared, and the lantern memory is earned.
      await h.touch('place', 'tree');
      await h.touch('corner', 'mat');
      await h.touch('corner', 'lantern');
      await h.until(() => h.state.finished);
      expect(h.memories, contains(StoryId.ezan));

      await _unmount(tester);
    },
  );

  testWidgets('prayer story: watching or looking at the stars both end well', (
    tester,
  ) async {
    for (final String view in <String>['watch', 'stars']) {
      final _Harness h = await _open(tester, const StoryRun(StoryId.prayer));
      await h.touch('view', view);
      await h.until(() => h.state.finished);
      expect(h.memories, contains(StoryId.prayer));
      expect(h.state.scene, 'end');
      await _unmount(tester);
    }
  });

  testWidgets(
    'songs are recited as a rhyme when no recording is bundled, played when it is',
    (tester) async {
      final _Harness recited = await _open(
        tester,
        const StoryRun(StoryId.ablution),
      );
      for (final String part in <String>[
        'hands',
        'mouthNose',
        'face',
        'arms',
        'head',
        'feet',
      ]) {
        await recited.touch('order', part);
      }
      await recited.until(() => recited.state.finished);
      expect(recited.speech.lines, contains('Şıp şıp, sıra sıra,'));
      await _unmount(tester);

      final FakeStoryAudio withSong = FakeStoryAudio(
        available: <String>{'song_ablution'},
      );
      final _Harness played = await _open(
        tester,
        const StoryRun(StoryId.ablution),
        recordings: withSong,
      );
      for (final String part in <String>[
        'hands',
        'mouthNose',
        'face',
        'arms',
        'head',
        'feet',
      ]) {
        await played.touch('order', part);
      }
      await played.until(() => played.state.singing);
      expect(withSong.played, <String>['song_ablution']);
      expect(played.speech.lines, isNot(contains('Şıp şıp, sıra sıra,')));
      withSong.current!.complete();
      await played.until(() => played.state.finished);
      await _unmount(tester);
    },
  );

  testWidgets('the child can play the story again and the memory stays', (
    tester,
  ) async {
    final _Harness h = await _open(tester, const StoryRun(StoryId.prayer));
    await h.touch('view', 'watch');
    await h.until(() => h.state.finished);

    await h.controller.restart();
    await tester.pump();
    expect(h.state.finished, isFalse);
    expect(h.memories, contains(StoryId.prayer), reason: 'the memory is kept');

    await h.touch('view', 'stars');
    await h.until(() => h.state.finished);
    expect(h.memories, <StoryId>{StoryId.prayer});

    await _unmount(tester);
  });

  testWidgets('starting from a later chapter shows what came before', (
    tester,
  ) async {
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.kite, chapter: 1),
    );
    expect(h.state.done, containsAll(<String>['efeHelped', 'minaHelped']));
    await _unmount(tester);
  });

  testWidgets('leaving stops speech, recordings and sound; nothing runs on', (
    tester,
  ) async {
    final FakeStoryAudio recordings = FakeStoryAudio(
      available: <String>{'ezan'},
    );
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.ezan),
      recordings: recordings,
    );
    await h.until(() => h.state.silent);

    await _unmount(tester);
    expect(recordings.stops, greaterThan(0));
    expect(h.speech.stops, greaterThan(0));
    expect(h.audio.stops, greaterThan(0));

    final int lines = h.speech.lines.length;
    await tester.pump(const Duration(seconds: 60));
    expect(h.speech.lines, hasLength(lines));
  });

  testWidgets('without a Turkish voice the story still plays through', (
    tester,
  ) async {
    final _Harness h = await _open(
      tester,
      const StoryRun(StoryId.prayer),
      speech: FakeSpeech(canSpeak: false),
    );
    await h.until(() => h.state.dock?.id == 'view');
    await h.until(() => h.state.finished, maxSeconds: 200);
    expect(h.memories, contains(StoryId.prayer));
    await _unmount(tester);
  });

  testWidgets('different characters speak with different voices', (
    tester,
  ) async {
    final _Harness h = await _open(tester, const StoryRun(StoryId.kite));
    await h.until(() => h.speech.lines.contains('Benimki de yere düştü.'));
    final int lila = h.speech.lines.indexOf(
      'Bak, Efe’nin uçurtması alçak bir dala takıldı.',
    );
    final int efe = h.speech.lines.indexOf('Uçurtmam dalda kaldı!');
    final int mina = h.speech.lines.indexOf('Benimki de yere düştü.');
    expect(<double>{
      h.speech.pitches[lila],
      h.speech.pitches[efe],
      h.speech.pitches[mina],
    }, hasLength(3));
    await _unmount(tester);
  });
}
