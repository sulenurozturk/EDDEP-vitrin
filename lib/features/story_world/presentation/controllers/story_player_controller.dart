import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/settings/age_group.dart';
import '../../../../core/settings/settings_providers.dart';
import '../../../../shared/narration/narrator.dart';
import '../../../../shared/narration/pausable_speech.dart';
import '../../../awakening_sky/domain/services/scene_audio_service.dart';
import '../../../awakening_sky/domain/services/speech_service.dart';
import '../../../awakening_sky/presentation/providers/awakening_sky_providers.dart';
import '../../domain/services/story_audio_service.dart';
import '../../domain/services/story_clip_service.dart';
import '../../domain/story.dart';
import '../../domain/story_scripts.dart';
import '../../domain/story_step.dart';
import '../../domain/story_world.dart';
import '../../domain/voice_lines.dart';
import '../providers/story_providers.dart';
import '../state/story_player_state.dart';

/// Runs one story: narration, touch invitations, songs and the memory.
///
/// Nothing can be failed. A touch on the "wrong" picture only makes Lila point
/// to the right one; if the child does nothing a hint appears and, after a
/// while, Lila carries on for them, so a story always reaches its end.
class StoryPlayerController extends Notifier<StoryPlayerState> {
  StoryPlayerController(this.run);

  final StoryRun run;

  /// Spoken as the first hint for older children: a question instead of a
  /// pointer. The direct hint follows a little later.
  static const String questionHint = MapScript.questionHint;

  /// Time given to each verse when a song recording plays.
  static const Duration _verseLength = Duration(seconds: 6);

  /// The shortest wait after the last hint before Lila chooses for the child.
  static const Duration _minimumGrace = Duration(seconds: 5);

  late SceneAudioService _sceneAudio;
  late StoryAudioService _recordings;
  late StoryClipService _clips;
  late PausableSpeech _speech;
  late Narrator _narrator;
  late Narrator _hintNarrator;
  double _pitch = SpeechService.defaultPitch;
  double _hintPitch = SpeechService.defaultPitch;

  bool _active = true;
  bool _started = false;
  Timer? _hintTimer;
  Timer? _autoTimer;
  Timer? _directHintTimer;
  Completer<_Pick?>? _pickWaiter;
  StoryDock? _liveDock;
  Ask? _liveAsk;

  /// True while the app is in the background: no hint is spoken and, above
  /// all, no choice is made for the child.
  bool _paused = false;

  /// The hint being spoken right now, if any. Both narrators share one voice,
  /// so pausing silences the voice only when it is a hint that speaks.
  int? _speakingHint;

  /// The question that is open right now, so [resume] can restart its timers.
  _AskTiming? _timing;

  /// How far the hints of the open question have gone: 0 none yet, 1 the
  /// spoken question, 2 the direct hint.
  int _hintStage = 0;

  @override
  StoryPlayerState build() {
    _speech = PausableSpeech(ref.watch(speechServiceProvider));
    _sceneAudio = ref.watch(sceneAudioServiceProvider);
    _recordings = ref.watch(storyAudioServiceProvider);
    _clips = ref.watch(storyClipServiceProvider);
    _narrator = Narrator(
      (String text) => _speech.speak(text, pitch: _pitch),
      _speech.stop,
    );
    _hintNarrator = Narrator(
      (String text) => _speech.speak(text, pitch: _hintPitch),
      _speech.stop,
    );
    ref.onDispose(_shutDown);
    return StoryPlayerState(done: _entryMarks());
  }

  Set<String> _entryMarks() {
    final Story story = StoryScripts.of(run.story);
    return <String>{...story.chapters[run.chapter].entryMarks};
  }

  /// Starts the story once. Later calls are ignored (use [restart]).
  void start() {
    if (_started || !_active) return;
    _started = true;
    unawaited(_play());
  }

  /// Plays the story again from the chapter it started at.
  Future<void> restart() async {
    if (!_active) return;
    try {
      await _interrupt();
    } catch (error, stack) {
      debugPrint('Could not stop the story cleanly: $error\n$stack');
    }
    // The child may have left while the story was being stopped.
    if (!_active) return;
    state = StoryPlayerState(done: _entryMarks());
    _started = true;
    unawaited(_play());
  }

  /// The child touched option [optionId] of the current invitation.
  void pick(String optionId) {
    final Completer<_Pick?>? waiter = _pickWaiter;
    final StoryDock? dock = _liveDock;
    final Ask? ask = _liveAsk;
    if (!_active ||
        waiter == null ||
        waiter.isCompleted ||
        dock == null ||
        ask == null ||
        !dock.enabled) {
      return;
    }
    if (!dock.options.any((StoryOption o) => o.id == optionId)) return;
    if (dock.used.contains(optionId)) return;

    if (ask.mode == AskMode.sequence && ask.ordered) {
      final String expected = _expected(dock);
      if (optionId != expected) {
        // Never a mistake: point to the right picture. Lila's own choice is
        // counted down only once the hints have run their course.
        _showHint(ask, dock, expected, last: _hintStage >= 2);
        return;
      }
    }
    waiter.complete(_Pick(optionId, byChild: true));
  }

  // ------------------------------------------------------------ the story

  Future<void> _play() async {
    final int token = _narrator.begin();
    final Story story = StoryScripts.of(run.story);
    bool completed = true;
    try {
      // A film with its own sound keeps the other ambience away.
      if (story.world != StoryWorld.prayerGarden && !story.id.hasSoundtrack) {
        _background(_sceneAudio.startAmbience());
      }
      for (final StoryChapter chapter in story.chapters.sublist(run.chapter)) {
        if (!await _execute(chapter.steps, token)) {
          completed = false;
          break;
        }
      }
    } catch (error, stack) {
      // A failed voice, clip or sound must never strand the child: the story
      // ends the normal way, with the dock and the next step within reach.
      debugPrint('Story ${story.id.name} stopped by an error: $error\n$stack');
    }
    if (!completed || !_narrator.isCurrent(token)) return;
    await _finish(story);
  }

  /// The normal end of a story, also reached after an error.
  Future<void> _finish(Story story) async {
    // Read before anything is awaited: the save below must not depend on this
    // controller's ref, which is gone if the child leaves right at the end.
    final StoryMemoryNotifier memory = ref.read(storyMemoryProvider.notifier);
    final StoryHistoryNotifier history = ref.read(
      storyHistoryProvider.notifier,
    );
    _cancelAskTimers();
    _timing = null;
    _liveDock = null;
    _liveAsk = null;
    state = state.copyWith(
      finished: true,
      isSpeaking: false,
      singing: false,
      silent: false,
      clearDock: true,
    );
    _background(_sceneAudio.duck(ducked: false));
    try {
      await memory.earn(story.id);
    } catch (error, stack) {
      debugPrint(
        'Could not keep the memory of ${story.id.name}: $error\n$stack',
      );
    }
    try {
      await history.record(story.id);
    } catch (error, stack) {
      debugPrint('Could not record ${story.id.name}: $error\n$stack');
    }
  }

  /// Runs a sound or speech call nobody waits for; a failure is only logged.
  void _background(Future<Object?> task) {
    unawaited(
      task.then<void>(
        (Object? _) {},
        onError: (Object error, StackTrace stack) {
          debugPrint('Background call failed: $error');
        },
      ),
    );
  }

  Future<bool> _execute(List<StoryStep> steps, int token) async {
    for (final StoryStep step in steps) {
      if (!_narrator.isCurrent(token)) return false;
      final bool ok = switch (step) {
        Say() => await _say(step, token),
        Pause() => await _narrator.wait(token, step.duration),
        SetScene() => _setScene(step.scene),
        Mark() => _mark(step.milestone),
        Ask() => await _ask(step, token),
        Branch() => await _execute(step.build(state.choices), token),
        Song() => await _sing(step, token),
        Recording() => await _listen(step, token),
        PlayClip() => await _clip(step, token),
      };
      if (!ok) return false;
    }
    return true;
  }

  bool _setScene(String scene) {
    state = state.copyWith(scene: scene);
    return true;
  }

  bool _mark(String milestone) {
    state = state.copyWith(done: <String>{...state.done, milestone});
    return true;
  }

  Future<bool> _say(Say step, int token) async {
    _pitch = step.speaker.pitch;
    state = state.copyWith(speaker: step.speaker);
    _background(_sceneAudio.duck(ducked: true));
    final bool ok = await _narrator.say(
      token,
      step.text,
      onSpeaking: (bool speaking) {
        if (_narrator.isCurrent(token)) {
          state = state.copyWith(isSpeaking: speaking);
        }
      },
    );
    if (ok) _background(_sceneAudio.duck(ducked: false));
    return ok;
  }

  // ----------------------------------------------------------------- asks

  Future<bool> _ask(Ask ask, int token) async {
    StoryDock dock = StoryDock(
      id: ask.id,
      options: ask.options,
      mode: ask.mode,
      hintOption: ask.glowsFromStart ? ask.options.first.id : null,
    );
    _liveAsk = ask;
    String lastPick = ask.options.first.id;

    while (true) {
      _liveDock = dock;
      state = state.copyWith(dock: dock);
      final _Pick? pick = await _waitForPick(ask, dock, token);
      if (pick == null || !_narrator.isCurrent(token)) return false;

      await _hintNarrator.cancel();
      // The child may have left while the hint was being silenced.
      if (!_active || !_narrator.isCurrent(token)) return false;
      if (ask.answer != null && pick.id != ask.answer) {
        dock = dock.copyWith(clearHint: true, enabled: false);
        _liveDock = dock;
        state = state.copyWith(dock: dock);
        _background(_sceneAudio.playChime());
        final List<StoryStep>? merry = ask.reactions[pick.id];
        if (merry != null && !await _execute(merry, token)) return false;
        dock = dock.copyWith(enabled: true);
        continue;
      }
      lastPick = pick.id;
      dock = dock.copyWith(
        used: <String>{...dock.used, pick.id},
        clearHint: true,
        enabled: false,
      );
      _liveDock = dock;
      state = state.copyWith(dock: dock);
      _background(_sceneAudio.playChime());

      final List<StoryStep>? reaction = ask.reactions[pick.id];
      if (reaction != null && !await _execute(reaction, token)) return false;

      final bool complete =
          ask.mode == AskMode.choose || dock.used.length >= ask.options.length;
      if (complete) break;
      dock = dock.copyWith(enabled: true);
    }

    _liveDock = null;
    _liveAsk = null;
    state = state.copyWith(
      clearDock: true,
      choices: <String, String>{
        ...state.choices,
        ask.id: ask.mode == AskMode.choose ? lastPick : 'done',
      },
    );
    return true;
  }

  String _expected(StoryDock dock) {
    return dock.options
        .firstWhere(
          (StoryOption o) => !dock.used.contains(o.id),
          orElse: () => dock.options.last,
        )
        .id;
  }

  Future<_Pick?> _waitForPick(Ask ask, StoryDock dock, int token) async {
    final Completer<_Pick?> waiter = _pickWaiter = Completer<_Pick?>();
    _cancelAskTimers();
    final String target = ask.answer ?? _expected(dock);
    // Read when the question opens, so a change made by a parent applies to the
    // next question and never to one that is already running.
    final AgeGroup age = ref.read(appSettingsProvider).ageGroup;
    _timing = _AskTiming(ask, dock, target, token, waiter, age);
    _hintStage = 0;
    // While the app is in the background the clock waits for [resume].
    _scheduleAskTimers();
    final _Pick? pick = await waiter.future;
    _cancelAskTimers();
    _timing = null;
    return pick;
  }

  /// True while the open question may still hint or be answered by Lila.
  bool _askLive(_AskTiming timing) =>
      _active &&
      !_paused &&
      _narrator.isCurrent(timing.token) &&
      !timing.waiter.isCompleted;

  /// Starts the timers for the stage the open question has reached. Hints come
  /// first; the countdown to Lila's own choice only begins once the last hint
  /// has been spoken, so the child always gets the full hint before anything
  /// is chosen for them.
  void _scheduleAskTimers() {
    final _AskTiming? timing = _timing;
    if (timing == null || !_askLive(timing)) return;
    _cancelAskTimers();
    final AgeGroup age = timing.age;
    switch (_hintStage) {
      case 0:
        _hintTimer = Timer(age.hintAfter, () {
          if (!_askLive(timing)) return;
          // No spoken question over a film that has its own voices.
          final bool question =
              age.asksQuestionFirst && !run.story.hasSoundtrack;
          _hintStage = age.asksQuestionFirst ? 1 : 2;
          _showHint(
            timing.ask,
            timing.dock,
            timing.target,
            question: question,
            last: !age.asksQuestionFirst,
          );
          if (age.asksQuestionFirst) _scheduleAskTimers();
        });
      case 1:
        _directHintTimer = Timer(AgeGroup.questionToDirect, () {
          if (!_askLive(timing)) return;
          _hintStage = 2;
          _showHint(timing.ask, timing.dock, timing.target, last: true);
        });
      default:
        _armAuto();
    }
  }

  /// Starts the countdown to Lila's own choice (once per question).
  void _armAuto() {
    final _AskTiming? timing = _timing;
    if (timing == null || _autoTimer != null || !_askLive(timing)) return;
    final AgeGroup age = timing.age;
    // What is left of the old "autoAfter" once the hints have come and gone.
    Duration grace =
        age.autoAfter -
        age.hintAfter -
        (age.asksQuestionFirst ? AgeGroup.questionToDirect : Duration.zero);
    if (grace < _minimumGrace) grace = _minimumGrace;
    _autoTimer = Timer(grace, () {
      if (_askLive(timing)) {
        timing.waiter.complete(_Pick(timing.target, byChild: false));
      }
    });
  }

  /// The app went to the background: hints and the countdown stop, Lila's
  /// voice, clips and songs hold, and nothing is chosen for the child until
  /// [resume].
  void pause() {
    if (!_active || _paused) return;
    _paused = true;
    _cancelAskTimers();
    if (_speakingHint != null) _background(_hintNarrator.cancel());
    _background(_sceneAudio.stop());
    // Lila's sentence, a film clip and a song all hold where they are; the
    // story waits for them, so nothing moves on while the app is away.
    _background(_speech.pause());
    _background(_clips.pause());
    _background(_recordings.pause());
  }

  /// The app is back: the open question carries on from the hint it had reached
  /// and the ambience returns.
  void resume() {
    if (!_active || !_paused) return;
    _paused = false;
    // A cut sentence is said again from its start; a clip or song plays on.
    _speech.resume();
    _background(_clips.resume());
    _background(_recordings.resume());
    if (!state.silent && !state.singing && !state.finished) {
      final Story story = StoryScripts.of(run.story);
      if (story.world != StoryWorld.prayerGarden && !story.id.hasSoundtrack) {
        _background(_sceneAudio.startAmbience());
      }
    }
    _scheduleAskTimers();
  }

  void _showHint(
    Ask ask,
    StoryDock dock,
    String target, {
    bool question = false,
    bool last = true,
  }) {
    final StoryDock hinted = dock.copyWith(hintOption: target);
    _liveDock = hinted;
    state = state.copyWith(dock: hinted);
    final String? line = question ? questionHint : ask.hints[target];
    if (line == null) {
      if (last) _armAuto();
      return;
    }
    _hintPitch = ask.hintSpeaker.pitch;
    _background(_hintNarrator.cancel());
    final int hintToken = _hintNarrator.begin();
    _speakingHint = hintToken;
    unawaited(
      _afterHint(
        _hintNarrator.say(hintToken, line).whenComplete(() {
          if (_speakingHint == hintToken) _speakingHint = null;
        }),
        last: last,
        timing: _timing,
      ),
    );
  }

  /// Waits for a spoken hint to end; after the last one the countdown to
  /// Lila's own choice begins. An error in the voice only ends the wait.
  Future<void> _afterHint(
    Future<bool> spoken, {
    required bool last,
    required _AskTiming? timing,
  }) async {
    try {
      await spoken;
    } catch (error, stack) {
      debugPrint('Hint could not be spoken: $error\n$stack');
    }
    // A hint of an earlier question must not start the next question's clock.
    if (last && identical(timing, _timing)) _armAuto();
  }

  void _cancelAskTimers() {
    _hintTimer?.cancel();
    _directHintTimer?.cancel();
    _autoTimer?.cancel();
    _hintTimer = null;
    _directHintTimer = null;
    _autoTimer = null;
  }

  // ---------------------------------------------------- songs & recordings

  Future<bool> _sing(Song song, int token) async {
    state = state.copyWith(singing: true);
    _background(_sceneAudio.duck(ducked: true));
    // With a recording the verses are paced evenly over the scene changes.
    final List<Timer> pacing = <Timer>[];
    if (song.lineScenes.isNotEmpty &&
        await _recordings.isAvailable(song.recording)) {
      final int n = song.lineScenes.length;
      for (int i = 0; i < n; i++) {
        pacing.add(
          Timer(_verseLength * i, () {
            if (_narrator.isCurrent(token)) _setScene(song.lineScenes[i]);
          }),
        );
      }
    }
    final bool played = await _recordings.playToEnd(song.recording);
    for (final Timer t in pacing) {
      t.cancel();
    }
    if (!_narrator.isCurrent(token)) return false;
    if (!played) {
      // No recording is bundled yet: Lila recites the words as a rhyme.
      for (int i = 0; i < song.lines.length; i++) {
        if (i < song.lineScenes.length) _setScene(song.lineScenes[i]);
        if (!await _say(Say(Speaker.lila, song.lines[i]), token)) return false;
        if (!await _narrator.wait(token, const Duration(milliseconds: 250))) {
          return false;
        }
      }
    }
    state = state.copyWith(singing: false, isSpeaking: false);
    _background(_sceneAudio.duck(ducked: false));
    return true;
  }

  Future<bool> _clip(PlayClip step, int token) async {
    // The line is spoken while the clip plays; the story goes on when both end.
    final Say? line = step.say;
    final Future<bool> spoken = line == null
        ? Future<bool>.value(true)
        : _say(line, token);
    final bool played = await _clips.play(step.name);
    if (_narrator.isCurrent(token) && played) {
      state = state.copyWith(filmShown: true);
    }
    final bool ok = await spoken;
    return ok && _narrator.isCurrent(token);
  }

  Future<bool> _listen(Recording step, int token) async {
    // Everything else falls silent: no speech, no ambience, no touch task.
    _cancelAskTimers();
    await _hintNarrator.cancel();
    await _sceneAudio.stop();
    if (!_active || !_narrator.isCurrent(token)) return false;
    state = state.copyWith(silent: true, isSpeaking: false);
    final bool available = await _recordings.isAvailable(step.recording);
    if (!_narrator.isCurrent(token)) return false;
    final bool ok = available
        ? await _playRecording(step.recording, token)
        : await _narrator.wait(token, step.fallbackSilence);
    if (!ok) return false;
    state = state.copyWith(silent: false);
    return true;
  }

  Future<bool> _playRecording(String name, int token) async {
    await _recordings.playToEnd(name);
    return _narrator.isCurrent(token);
  }

  // -------------------------------------------------------------- cleanup

  Future<void> _interrupt() async {
    _cancelAskTimers();
    final Completer<_Pick?>? waiter = _pickWaiter;
    _pickWaiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete(null);
    _liveDock = null;
    _liveAsk = null;
    _timing = null;
    _hintStage = 0;
    await _narrator.cancel();
    await _hintNarrator.cancel();
    await _recordings.stop();
    await _clips.release();
  }

  void _shutDown() {
    _active = false;
    _cancelAskTimers();
    final Completer<_Pick?>? waiter = _pickWaiter;
    if (waiter != null && !waiter.isCompleted) waiter.complete(null);
    _narrator.dispose();
    _hintNarrator.dispose();
    _background(_recordings.stop());
    _background(_clips.release());
    _background(_sceneAudio.stop());
  }
}

/// What one open question needs to (re)start its hint and auto timers.
class _AskTiming {
  const _AskTiming(
    this.ask,
    this.dock,
    this.target,
    this.token,
    this.waiter,
    this.age,
  );

  final Ask ask;
  final StoryDock dock;
  final String target;
  final int token;
  final Completer<_Pick?> waiter;
  final AgeGroup age;
}

class _Pick {
  const _Pick(this.id, {required this.byChild});

  final String id;

  /// False when Lila carried on because the child did not touch anything.
  final bool byChild;
}
