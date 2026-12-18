import 'dart:async';

import 'package:eddep/features/awakening_sky/domain/services/speech_service.dart';
import 'package:eddep/shared/narration/pausable_speech.dart';
import 'package:flutter_test/flutter_test.dart';

/// A voice whose sentences end only when the test says so (or when stopped).
class _SlowVoice implements SpeechService {
  final List<String> started = <String>[];
  int stops = 0;
  Completer<bool>? _current;

  @override
  Future<bool> speak(String text, {double pitch = 1.1}) {
    started.add(text);
    final Completer<bool> sentence = _current = Completer<bool>();
    return sentence.future;
  }

  /// The sentence being spoken reaches its end.
  void finish() => _current?.complete(true);

  @override
  Future<void> stop() async {
    stops++;
    final Completer<bool>? sentence = _current;
    if (sentence != null && !sentence.isCompleted) sentence.complete(false);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late _SlowVoice voice;
  late PausableSpeech speech;

  setUp(() {
    voice = _SlowVoice();
    speech = PausableSpeech(voice);
  });

  test('a sentence spoken without a pause ends normally', () async {
    final Future<bool> said = speech.speak('Merhaba');
    voice.finish();
    expect(await said, isTrue);
    expect(voice.started, <String>['Merhaba']);
  });

  test('a pause cuts the sentence; resume says it again from the start', () async {
    bool? result;
    unawaited(speech.speak('Ben Lila.').then((bool r) => result = r));
    await pumpEventQueue();

    await speech.pause();
    await pumpEventQueue();
    expect(voice.stops, 1, reason: 'the voice falls silent at once');
    expect(result, isNull, reason: 'the sentence waits for the app');
    expect(voice.started, <String>['Ben Lila.']);

    speech.resume();
    await pumpEventQueue();
    expect(voice.started, <String>['Ben Lila.', 'Ben Lila.']);
    voice.finish();
    await pumpEventQueue();
    expect(result, isTrue);
  });

  test('a sentence asked for while paused waits for resume', () async {
    await speech.pause();
    bool? result;
    unawaited(speech.speak('Çiçeğe dokunur musun?').then((bool r) => result = r));
    await pumpEventQueue();
    expect(voice.started, isEmpty);

    speech.resume();
    await pumpEventQueue();
    expect(voice.started, <String>['Çiçeğe dokunur musun?']);
    voice.finish();
    await pumpEventQueue();
    expect(result, isTrue);
  });

  test('stop ends a waiting sentence, and speech stays paused', () async {
    await speech.pause();
    bool? first;
    unawaited(speech.speak('Bir').then((bool r) => first = r));
    await pumpEventQueue();

    await speech.stop();
    await pumpEventQueue();
    expect(first, isFalse);
    expect(voice.started, isEmpty);

    // A sentence asked for after the stop still waits, as the app is away.
    bool? second;
    unawaited(speech.speak('İki').then((bool r) => second = r));
    await pumpEventQueue();
    expect(second, isNull);
    speech.resume();
    await pumpEventQueue();
    voice.finish();
    await pumpEventQueue();
    expect(second, isTrue);
    expect(voice.started, <String>['İki']);
  });

  test('stop while speaking ends the sentence without saying it again', () async {
    bool? result;
    unawaited(speech.speak('Hoşça kal').then((bool r) => result = r));
    await pumpEventQueue();
    await speech.stop();
    await pumpEventQueue();
    expect(result, isFalse);
    expect(voice.started, <String>['Hoşça kal']);
  });

  test('pausing twice, or resuming when not paused, changes nothing', () async {
    speech.resume();
    await speech.pause();
    await speech.pause();
    expect(voice.stops, 1);
    expect(speech.isPaused, isTrue);
    speech.resume();
    expect(speech.isPaused, isFalse);
  });
}
