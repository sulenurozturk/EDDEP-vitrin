import 'package:eddep/core/settings/app_settings.dart';
import 'package:eddep/core/settings/settings_providers.dart';
import 'package:eddep/core/settings/settings_repository.dart';
import 'package:eddep/core/utils/clock.dart';
import 'package:eddep/features/parent_area/domain/notification_content.dart';
import 'package:eddep/features/parent_area/domain/notification_planner.dart';
import 'package:eddep/features/parent_area/domain/notification_state.dart';
import 'package:eddep/features/parent_area/presentation/providers/parent_providers.dart';
import 'package:eddep/features/story_world/domain/story_completion.dart';
import 'package:eddep/features/story_world/domain/story_world.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_notification_service.dart';

StoryCompletion _done(StoryId story, DateTime at) => StoryCompletion(story, at);

NotificationSettings _on({
  bool quiet = true,
  DeliveryMode mode = DeliveryMode.afterLeaving,
}) => NotificationSettings(
  enabled: true,
  quietEnabled: quiet,
  deliveryMode: mode,
);

void main() {
  final DateTime noon = DateTime(2026, 9, 30, 12);

  group('planner', () {
    test('plans nothing when notifications are off or nothing is pending', () {
      final NotificationState pending = NotificationState(
        pending: <StoryCompletion>[_done(StoryId.kite, noon)],
      );
      expect(
        NotificationPlanner.plan(
          now: noon,
          settings: const NotificationSettings(),
          state: pending,
          totalsByStory: const {},
        ),
        isNull,
      );
      expect(
        NotificationPlanner.plan(
          now: noon,
          settings: _on(),
          state: const NotificationState(),
          totalsByStory: const {},
        ),
        isNull,
      );
    });

    test('delivers right away when the day is free and it is not quiet', () {
      final NotificationPlan plan = NotificationPlanner.plan(
        now: noon,
        settings: _on(),
        state: NotificationState(
          pending: <StoryCompletion>[_done(StoryId.kite, noon)],
        ),
        totalsByStory: const {StoryId.kite: 1},
      )!;
      expect(plan.deliverAt, noon);
      expect(plan.covers, 1);
    });

    test('at most one notification a day: the next waits for tomorrow', () {
      final NotificationPlan plan = NotificationPlanner.plan(
        now: noon,
        settings: _on(),
        state: NotificationState(
          pending: <StoryCompletion>[_done(StoryId.kite, noon)],
          lastDelivered: DateTime(2026, 9, 30, 9),
        ),
        totalsByStory: const {},
      )!;
      // Tomorrow, and not before the quiet hours end at 08:00.
      expect(plan.deliverAt, DateTime(2026, 10, 1, 8));
    });

    test('quiet hours across midnight move delivery to their end', () {
      NotificationPlan planAt(DateTime now) => NotificationPlanner.plan(
        now: now,
        settings: _on(),
        state: NotificationState(
          pending: <StoryCompletion>[_done(StoryId.seedAndFlower, now)],
        ),
        totalsByStory: const {},
      )!;
      expect(
        planAt(DateTime(2026, 9, 30, 22, 30)).deliverAt,
        DateTime(2026, 10, 1, 8),
      );
      expect(
        planAt(DateTime(2026, 10, 1, 6, 15)).deliverAt,
        DateTime(2026, 10, 1, 8),
      );
      expect(
        planAt(DateTime(2026, 10, 1, 8)).deliverAt,
        DateTime(2026, 10, 1, 8),
      );
      expect(
        planAt(DateTime(2026, 9, 30, 20, 59)).deliverAt,
        DateTime(2026, 9, 30, 20, 59),
      );
    });

    test('quiet hours within one day work too, and can be switched off', () {
      final NotificationSettings lunch = const NotificationSettings(
        enabled: true,
        quietStartMinutes: 13 * 60,
        quietEndMinutes: 15 * 60,
      );
      final NotificationState state = NotificationState(
        pending: <StoryCompletion>[_done(StoryId.picnic, noon)],
      );
      expect(
        NotificationPlanner.plan(
          now: DateTime(2026, 9, 30, 14),
          settings: lunch,
          state: state,
          totalsByStory: const {},
        )!.deliverAt,
        DateTime(2026, 9, 30, 15),
      );
      expect(
        NotificationPlanner.plan(
          now: DateTime(2026, 9, 30, 22),
          settings: _on(quiet: false),
          state: state,
          totalsByStory: const {},
        )!.deliverAt,
        DateTime(2026, 9, 30, 22),
      );
    });

    test('with a chosen time nothing goes out earlier than that time', () {
      final NotificationSettings evening = _on(mode: DeliveryMode.atTime);
      final NotificationState state = NotificationState(
        pending: <StoryCompletion>[_done(StoryId.kite, noon)],
      );
      expect(
        NotificationPlanner.plan(
          now: noon,
          settings: evening,
          state: state,
          totalsByStory: const {},
        )!.deliverAt,
        DateTime(2026, 9, 30, 19),
      );
      // It is already past 19:00: tomorrow at 19:00.
      expect(
        NotificationPlanner.plan(
          now: DateTime(2026, 9, 30, 19, 30),
          settings: evening,
          state: state,
          totalsByStory: const {},
        )!.deliverAt,
        DateTime(2026, 10, 1, 19),
      );
    });

    test('a chosen time inside quiet hours is moved after them', () {
      final NotificationSettings late = const NotificationSettings(
        enabled: true,
        deliveryMode: DeliveryMode.atTime,
        deliveryMinutes: 22 * 60,
      );
      final NotificationPlan plan = NotificationPlanner.plan(
        now: noon,
        settings: late,
        state: NotificationState(
          pending: <StoryCompletion>[_done(StoryId.kite, noon)],
        ),
        totalsByStory: const {},
      )!;
      expect(plan.deliverAt, DateTime(2026, 10, 1, 8));
    });

    test('several stories in a stretch become a single summary', () {
      final NotificationPlan plan = NotificationPlanner.plan(
        now: noon,
        settings: _on(),
        state: NotificationState(
          pending: <StoryCompletion>[
            _done(StoryId.kite, noon),
            _done(StoryId.picnic, noon),
            _done(StoryId.seedAndFlower, noon),
          ],
        ),
        totalsByStory: const {},
      )!;
      expect(plan.covers, 3);
      expect(plan.content.body, contains('3 hikâye tamamlandı'));
      expect(
        plan.content.body,
        contains('tohum ve çiçek, uçurtma ve piknik sofrası'),
      );
    });
  });

  group('texts', () {
    NotificationContent single(StoryId id, {int total = 1}) =>
        NotificationTexts.forCompletions(
          <StoryCompletion>[_done(id, DateTime(2026))],
          totalsByStory: {id: total},
        );

    test('use the specified messages for the five given stories', () {
      expect(
        single(StoryId.kite).body,
        startsWith('🪁 Uçurtma ekibi görevdeydi!'),
      );
      expect(
        single(StoryId.seedAndFlower).body,
        startsWith('🌱 Minik tohum büyüdü!'),
      );
      expect(
        single(StoryId.ablution).body,
        startsWith('💧 Damla’dan küçük haber'),
      );
      expect(
        single(StoryId.picnic, total: 1).body,
        startsWith('🍎 Lila’dan sofra haberi!'),
      );
      expect(
        single(StoryId.picnic, total: 2).body,
        startsWith('🧺 Piknik sepeti raporu'),
      );
      expect(single(StoryId.picnic, total: 3).body, startsWith('🍎'));
    });

    test('never name the child, never claim learning, never press', () {
      final List<String> all = <String>[
        for (final StoryId id in StoryId.values) single(id).body,
        single(StoryId.picnic, total: 2).body,
        NotificationTexts.forCompletions(<StoryCompletion>[
          for (final StoryId id in StoryId.values) _done(id, DateTime(2026)),
        ], totalsByStory: const {}).body,
        NotificationTexts.title,
      ];
      for (final String text in all) {
        final String lower = text.toLowerCase();
        expect(
          lower,
          isNot(contains('öğren')),
          reason: 'no claim of learning: $text',
        );
        expect(lower, isNot(contains('mutlaka')), reason: text);
        expect(lower, isNot(contains('unutma')), reason: text);
        expect(lower, isNot(contains('geç kal')), reason: text);
        expect(lower, isNot(contains('yapmalı')), reason: text);
        expect(lower, isNot(contains('sorumlu')), reason: text);
        expect(
          text.length,
          lessThan(240),
          reason: 'short enough to read: $text',
        );
      }
    });

    test('the call to prayer and prayer are never made a joke', () {
      for (final String text in <String>[
        NotificationTexts.ezan,
        NotificationTexts.prayer,
      ]) {
        expect(text, isNot(contains('!')));
        expect(text.toLowerCase(), isNot(contains('şaka')));
        expect(
          text,
          isNot(contains('‘')),
          reason: 'no cute speaking objects here',
        );
      }
    });

    test(
      'explores and talks: they invite a chat instead of assigning a task',
      () {
        expect(single(StoryId.kite).body, contains('keşfettik'));
        expect(single(StoryId.ablution).body, contains('keşfettik'));
        expect(single(StoryId.picnic, total: 2).body, contains('konuştuk'));
        expect(single(StoryId.ezan).body, contains('İsterseniz'));
      },
    );
  });

  group('notification centre', () {
    late FakeNotificationService service;
    late DateTime now;
    late ProviderContainer container;

    ProviderContainer make({
      NotificationSettings? settings,
      NotificationState? state,
    }) {
      service = FakeNotificationService();
      final ProviderContainer c = ProviderContainer(
        overrides: [
          localNotificationServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(() => now),
          settingsRepositoryProvider.overrideWithValue(
            InMemorySettingsRepository(
              AppSettings(notifications: settings ?? _on()),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    NotificationCenter centre() => container.read(notificationCenterProvider);
    NotificationState state() => container.read(notificationStateProvider);

    setUp(() => now = DateTime(2026, 9, 30, 12));

    test(
      'nothing is shown while the app is in use; it goes out when the app leaves',
      () async {
        container = make();
        await centre().storyCompleted(_done(StoryId.kite, now));
        expect(service.shown, isEmpty, reason: 'the child is still playing');
        expect(state().pending, hasLength(1));

        await centre().appBackgrounded();
        expect(service.shown, hasLength(1));
        expect(service.shown.single.body, contains('Uçurtma'));
        expect(state().pending, isEmpty);
        expect(state().lastDelivered, now);
      },
    );

    test(
      'a second story on the same day waits; it never becomes a second notification that day',
      () async {
        container = make();
        await centre().storyCompleted(_done(StoryId.kite, now));
        await centre().appBackgrounded();
        await centre().appForegrounded();

        now = DateTime(2026, 9, 30, 15);
        await centre().storyCompleted(_done(StoryId.picnic, now));
        await centre().appBackgrounded();

        expect(service.shown, hasLength(1));
        // It is prepared for tomorrow morning, after the quiet hours.
        expect(service.scheduled.single.$1, DateTime(2026, 10, 1, 8));

        // The child comes back: the scheduled one is withdrawn, the story waits.
        await centre().appForegrounded();
        expect(service.scheduled, isEmpty);
        expect(state().pending, hasLength(1));
      },
    );

    test(
      'leaving reports hidden and paused at once: still one notification',
      () async {
        container = make();
        await centre().storyCompleted(_done(StoryId.kite, now));
        await Future.wait(<Future<void>>[
          centre().appBackgrounded(),
          centre().appBackgrounded(),
        ]);
        expect(service.shown, hasLength(1));
        expect(state().pending, isEmpty);
      },
    );

    test('stories finished before the parent looks are one summary', () async {
      container = make();
      await centre().storyCompleted(_done(StoryId.kite, now));
      await centre().storyCompleted(_done(StoryId.ablution, now));
      await centre().appBackgrounded();
      expect(service.shown, hasLength(1));
      expect(service.shown.single.body, contains('2 hikâye tamamlandı'));
      expect(state().pending, isEmpty);
    });

    test(
      'in quiet hours it is scheduled, and withdrawn if the child returns first',
      () async {
        now = DateTime(2026, 9, 30, 22);
        container = make();
        await centre().storyCompleted(_done(StoryId.seedAndFlower, now));
        await centre().appBackgrounded();

        expect(service.shown, isEmpty);
        expect(service.scheduled.single.$1, DateTime(2026, 10, 1, 8));
        expect(state().armedFor, DateTime(2026, 10, 1, 8));

        now = DateTime(2026, 9, 30, 22, 10);
        await centre().appForegrounded();
        expect(service.scheduled, isEmpty);
        expect(state().armedFor, isNull);
        expect(
          state().pending,
          hasLength(1),
          reason: 'still to be reported later',
        );
      },
    );

    test(
      'a scheduled notification that fired while the app was closed counts as delivered',
      () async {
        now = DateTime(2026, 9, 30, 22);
        container = make();
        await centre().storyCompleted(_done(StoryId.seedAndFlower, now));
        await centre().appBackgrounded();

        now = DateTime(2026, 10, 1, 9);
        await centre().appForegrounded();
        expect(
          service.cancels,
          0,
          reason: 'nothing to withdraw, it already fired',
        );
        expect(state().pending, isEmpty);
        expect(state().lastDelivered, DateTime(2026, 10, 1, 8));
      },
    );

    test(
      'with a chosen time it is scheduled for that time, only while in the background',
      () async {
        container = make(settings: _on(mode: DeliveryMode.atTime));
        await centre().storyCompleted(_done(StoryId.kite, now));
        await centre().appBackgrounded();
        expect(service.shown, isEmpty);
        expect(service.scheduled.single.$1, DateTime(2026, 9, 30, 19));

        await centre().appForegrounded();
        expect(
          service.scheduled,
          isEmpty,
          reason: 'a child using the app is never disturbed',
        );
      },
    );

    test('off means nothing is prepared or shown', () async {
      container = make(settings: const NotificationSettings());
      await centre().storyCompleted(_done(StoryId.kite, now));
      await centre().appBackgrounded();
      expect(state().pending, isEmpty);
      expect(service.shown, isEmpty);
      expect(service.scheduled, isEmpty);
    });

    test(
      'permission is asked only when a parent switches notifications on',
      () async {
        container = make(settings: const NotificationSettings());
        await centre().storyCompleted(_done(StoryId.kite, now));
        await centre().appBackgrounded();
        await centre().appForegrounded();
        expect(service.permissionRequests, 0);

        expect(await centre().enable(), isTrue);
        expect(service.permissionRequests, 1);
        expect(
          container.read(appSettingsProvider).notifications.enabled,
          isTrue,
        );
      },
    );

    test('a refused permission leaves notifications off', () async {
      service = FakeNotificationService(grantsPermission: false);
      container = ProviderContainer(
        overrides: [
          localNotificationServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      expect(await centre().enable(), isFalse);
      expect(
        container.read(appSettingsProvider).notifications.enabled,
        isFalse,
      );
    });

    test(
      'switching off clears everything that was waiting or scheduled',
      () async {
        now = DateTime(2026, 9, 30, 22);
        container = make();
        await centre().storyCompleted(_done(StoryId.kite, now));
        await centre().appBackgrounded();
        expect(service.scheduled, isNotEmpty);

        await centre().disable();
        expect(service.scheduled, isEmpty);
        expect(state().pending, isEmpty);
        expect(state().armedFor, isNull);
        expect(
          container.read(appSettingsProvider).notifications.enabled,
          isFalse,
        );
      },
    );

    test('the parent can preview what would go out next', () async {
      container = make();
      expect(centre().preview(), isNull);
      await centre().storyCompleted(_done(StoryId.ablution, now));
      expect(centre().preview()!.content.body, contains('abdest'));
    });
  });
}
