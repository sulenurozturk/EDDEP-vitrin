import 'package:eddep/features/awakening_sky/domain/services/scene_audio_service.dart';
import 'package:eddep/features/awakening_sky/domain/services/speech_service.dart';
import 'package:eddep/features/awakening_sky/presentation/awakening_sky_screen.dart';
import 'package:eddep/features/awakening_sky/presentation/providers/awakening_sky_providers.dart';
import 'package:eddep/features/awakening_sky/presentation/widgets/touch_flower.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSpeech implements SpeechService {
  _FakeSpeech({this.canSpeak = true});

  final bool canSpeak;
  final List<String> lines = <String>[];
  int stops = 0;

  @override
  Future<bool> speak(String text, {double pitch = 1.1}) async {
    lines.add(text);
    return canSpeak;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose() async {}
}

class _FakeAudio implements SceneAudioService {
  int ambienceStarts = 0;
  int chimes = 0;
  int stops = 0;

  @override
  Future<void> startAmbience() async => ambienceStarts++;

  @override
  Future<void> duck({required bool ducked}) async {}

  @override
  Future<void> playChime() async => chimes++;

  @override
  Future<void> playApplause() async {}

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose() async {}
}

Widget _app(_FakeSpeech speech, _FakeAudio audio, {VoidCallback? onOpenMap}) {
  return ProviderScope(
    overrides: [
      speechServiceProvider.overrideWithValue(speech),
      sceneAudioServiceProvider.overrideWithValue(audio),
    ],
    child: MaterialApp(home: AwakeningSkyScreen(onOpenMap: onOpenMap)),
  );
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  setUp(() {});

  testWidgets('plays the whole sequence in order and reacts to touches', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _FakeSpeech speech = _FakeSpeech();
    final _FakeAudio audio = _FakeAudio();
    int opened = 0;
    await tester.pumpWidget(_app(speech, audio, onOpenMap: () => opened++));
    await tester.pump();

    // Light and clouds first: nothing is said during dawn and descent.
    await tester.pump(const Duration(seconds: 12));
    expect(speech.lines, isEmpty);
    expect(audio.ambienceStarts, 1);
    expect(
      tester.widget<TouchFlower>(find.byType(TouchFlower)).visible,
      isFalse,
    );

    await tester.pump(const Duration(seconds: 2));
    expect(speech.lines, <String>['Merhaba...']);

    // Each of the first two lines is followed by a 2 s pause.
    await tester.pump(const Duration(milliseconds: 500));
    expect(speech.lines, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(speech.lines, <String>['Merhaba...', 'Ben Lila.']);

    await tester.pump(const Duration(seconds: 2));
    expect(speech.lines, hasLength(3));

    // The flower grows in, then Lila asks about it.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(speech.lines.last, 'Çiçeğe dokunur musun?');
    expect(
      tester.widget<TouchFlower>(find.byType(TouchFlower)).visible,
      isTrue,
    );

    await tester.tap(find.byType(TouchFlower));
    await tester.pump(const Duration(milliseconds: 400));
    expect(audio.chimes, 1);
    await tester.tap(find.byType(TouchFlower));
    await tester.pump(const Duration(seconds: 2));
    expect(audio.chimes, 2);

    // Lila celebrates, then the map opens once, however often it was touched.
    expect(opened, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(opened, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(opened, 1);

    await _unmount(tester);
    expect(audio.stops, greaterThan(0));
  });

  testWidgets('flower ignores touches before Lila invites the child', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _FakeAudio audio = _FakeAudio();
    await tester.pumpWidget(_app(_FakeSpeech(), audio));
    await tester.pump(const Duration(seconds: 3));
    await tester.tapAt(const Offset(400, 1000));
    await tester.pump();
    expect(audio.chimes, 0);

    await _unmount(tester);
  });

  testWidgets('leaving mid-scene stops sound and cancels the timeline', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _FakeSpeech speech = _FakeSpeech();
    final _FakeAudio audio = _FakeAudio();
    await tester.pumpWidget(_app(speech, audio));
    await tester.pump(const Duration(seconds: 14));
    expect(speech.lines, <String>['Merhaba...']);

    await _unmount(tester);
    expect(speech.stops, greaterThan(0));
    expect(audio.stops, greaterThan(0));

    await tester.pump(const Duration(seconds: 30));
    expect(speech.lines, <String>['Merhaba...']);
  });

  testWidgets('revisiting the scene restarts the sequence', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _FakeSpeech speech = _FakeSpeech();
    final _FakeAudio audio = _FakeAudio();
    await tester.pumpWidget(_app(speech, audio));
    await tester.pump(const Duration(seconds: 14));
    await _unmount(tester);

    await tester.pumpWidget(_app(speech, audio));
    await tester.pump();
    expect(audio.ambienceStarts, 2);
    await tester.pump(const Duration(seconds: 14));
    expect(speech.lines, <String>['Merhaba...', 'Merhaba...']);

    await _unmount(tester);
  });

  testWidgets('keeps its pacing when no voice is available', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final _FakeSpeech speech = _FakeSpeech(canSpeak: false);
    await tester.pumpWidget(_app(speech, _FakeAudio()));
    await tester.pump(const Duration(seconds: 40));

    expect(speech.lines, hasLength(4));
    expect(
      tester.widget<TouchFlower>(find.byType(TouchFlower)).visible,
      isTrue,
    );

    await _unmount(tester);
  });

  testWidgets('reduced motion shortens the camera moves but keeps the order', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final _FakeSpeech speech = _FakeSpeech();
    await tester.pumpWidget(_app(speech, _FakeAudio()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(speech.lines, <String>['Merhaba...']);

    await _unmount(tester);
  });
}
