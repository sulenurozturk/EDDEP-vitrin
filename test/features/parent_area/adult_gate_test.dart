import 'dart:math';

import 'package:eddep/core/utils/clock.dart';
import 'package:eddep/features/parent_area/data/preferences_adult_gate_repository.dart';
import 'package:eddep/features/parent_area/domain/adult_challenge.dart';
import 'package:eddep/features/parent_area/domain/adult_gate_state.dart';
import 'package:eddep/features/parent_area/presentation/widgets/adult_gate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime _now = DateTime(2026, 9, 30, 12);

/// A fresh "run of the app" that shares [repository] with earlier runs.
ProviderContainer _run(InMemoryAdultGateRepository repository) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      adultGateRepositoryProvider.overrideWithValue(repository),
      clockProvider.overrideWithValue(() => _now),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void _mistakes(ProviderContainer container, int count) {
  for (int i = 0; i < count; i++) {
    container.read(adultGateLockProvider.notifier).mistake();
  }
}

void main() {
  setUp(() => _now = DateTime(2026, 9, 30, 12));

  group('the challenge', () {
    test('is a two-digit multiplication of factors from 6 to 9', () {
      final Random random = Random(7);
      for (int i = 0; i < 200; i++) {
        final AdultChallenge c = AdultChallenge.generate(random);
        expect(c.left, inInclusiveRange(6, 9));
        expect(c.right, inInclusiveRange(6, 9));
        expect(c.answer, inInclusiveRange(36, 81));
        expect(c.isCorrect(c.answer), isTrue);
        expect(c.isCorrect(c.answer + 1), isFalse);
      }
    });
  });

  group('the lock', () {
    test('three wrong answers lock it for a minute', () {
      final ProviderContainer c = _run(InMemoryAdultGateRepository());
      final AdultGateLock lock = c.read(adultGateLockProvider.notifier);
      _mistakes(c, 2);
      expect(lock.isLocked, isFalse);
      _mistakes(c, 1);
      expect(lock.isLocked, isTrue);
      expect(lock.remaining, const Duration(minutes: 1));

      _now = _now.add(const Duration(seconds: 59));
      expect(lock.isLocked, isTrue);
      _now = _now.add(const Duration(seconds: 2));
      expect(lock.isLocked, isFalse);
    });

    test('the lock survives a new gate instance (persisted)', () {
      final InMemoryAdultGateRepository repository =
          InMemoryAdultGateRepository();
      _mistakes(_run(repository), 3);

      final ProviderContainer restarted = _run(repository);
      final AdultGateLock lock = restarted.read(adultGateLockProvider.notifier);
      expect(lock.isLocked, isTrue);
      expect(lock.remaining, const Duration(minutes: 1));

      // Mistakes before a lock are remembered too.
      final InMemoryAdultGateRepository other = InMemoryAdultGateRepository();
      _mistakes(_run(other), 2);
      final ProviderContainer again = _run(other);
      _mistakes(again, 1);
      expect(again.read(adultGateLockProvider.notifier).isLocked, isTrue);
    });

    test('the second lock is longer, then five and fifteen minutes', () {
      final ProviderContainer c = _run(InMemoryAdultGateRepository());
      final AdultGateLock lock = c.read(adultGateLockProvider.notifier);
      final List<Duration> expected = <Duration>[
        const Duration(minutes: 1),
        const Duration(minutes: 5),
        const Duration(minutes: 15),
        const Duration(minutes: 15),
      ];
      for (final Duration wait in expected) {
        _mistakes(c, 3);
        expect(lock.isLocked, isTrue);
        expect(lock.remaining, wait);
        _now = _now.add(wait + const Duration(seconds: 1));
        expect(lock.isLocked, isFalse);
      }
    });

    test('mistakes while it rests change nothing', () {
      final ProviderContainer c = _run(InMemoryAdultGateRepository());
      final AdultGateLock lock = c.read(adultGateLockProvider.notifier);
      _mistakes(c, 3);
      _mistakes(c, 5);
      expect(lock.remaining, const Duration(minutes: 1));
      _now = _now.add(const Duration(minutes: 2));
      _mistakes(c, 3);
      expect(lock.remaining, const Duration(minutes: 5));
    });

    test('a correct answer resets the mistakes and the escalation', () {
      final InMemoryAdultGateRepository repository =
          InMemoryAdultGateRepository();
      final ProviderContainer c = _run(repository);
      final AdultGateLock lock = c.read(adultGateLockProvider.notifier);
      _mistakes(c, 3);
      _now = _now.add(const Duration(minutes: 2));
      _mistakes(c, 2);

      lock.passed();
      expect(lock.isLocked, isFalse);
      expect(c.read(adultGateLockProvider).mistakes, 0);
      expect(c.read(adultGateLockProvider).locks, 0);

      // The reset is stored, and the next lock starts from a minute again.
      final ProviderContainer restarted = _run(repository);
      expect(restarted.read(adultGateLockProvider).locks, 0);
      _mistakes(restarted, 3);
      expect(
        restarted.read(adultGateLockProvider.notifier).remaining,
        const Duration(minutes: 1),
      );
    });

    test('a lock set absurdly far ahead is cut back to fifteen minutes', () {
      final InMemoryAdultGateRepository repository =
          InMemoryAdultGateRepository(
            AdultGateState(
              locks: 3,
              lockedUntil: _now.add(const Duration(days: 400)),
            ),
          );
      final AdultGateLock lock = _run(
        repository,
      ).read(adultGateLockProvider.notifier);
      expect(lock.remaining, const Duration(minutes: 15));
    });
  });

  group('the preference store', () {
    test('keeps the state across repositories', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      final AdultGateState state = AdultGateState(
        mistakes: 2,
        locks: 1,
        lockedUntil: DateTime(2026, 9, 30, 12, 5),
      );
      await PreferencesAdultGateRepository(preferences).save(state);

      final AdultGateState loaded = PreferencesAdultGateRepository(
        preferences,
      ).load();
      expect(loaded.mistakes, 2);
      expect(loaded.locks, 1);
      expect(loaded.lockedUntil, DateTime(2026, 9, 30, 12, 5));
    });

    test('damaged data starts fresh', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'adult_gate_state_v1': 'not json',
      });
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      final AdultGateState loaded = PreferencesAdultGateRepository(
        preferences,
      ).load();
      expect(loaded.mistakes, 0);
      expect(loaded.locks, 0);
      expect(loaded.lockedUntil, isNull);
    });
  });
}
