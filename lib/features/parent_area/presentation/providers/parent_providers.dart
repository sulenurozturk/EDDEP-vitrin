import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/settings/app_settings.dart';
import '../../../../core/settings/settings_providers.dart';
import '../../../../core/utils/clock.dart';
import '../../../story_world/domain/story_completion.dart';
import '../../../story_world/domain/story_world.dart';
import '../../../story_world/presentation/providers/story_providers.dart';
import '../../data/flutter_local_notification_service.dart';
import '../../data/preferences_notification_state_repository.dart';
import '../../domain/notification_planner.dart';
import '../../domain/notification_state.dart';
import '../../domain/notification_state_repository.dart';
import '../../domain/services/local_notification_service.dart';

/// Where the notification state is stored. `main` overrides this with the
/// persistent store.
final notificationStateRepositoryProvider =
    Provider<NotificationStateRepository>(
      (Ref ref) => InMemoryNotificationStateRepository(),
    );

/// Shows local notifications. Override in tests.
final localNotificationServiceProvider = Provider<LocalNotificationService>(
  (Ref ref) => FlutterLocalNotificationService(),
);

/// Finished stories waiting to be reported, and what was already delivered.
final notificationStateProvider =
    NotifierProvider<NotificationStateNotifier, NotificationState>(
      NotificationStateNotifier.new,
    );

class NotificationStateNotifier extends Notifier<NotificationState> {
  @override
  NotificationState build() =>
      ref.watch(notificationStateRepositoryProvider).load();

  Future<void> update(
    NotificationState Function(NotificationState current) change,
  ) async {
    state = change(state);
    await ref.read(notificationStateRepositoryProvider).save(state);
  }
}

/// Prepares and delivers the parents' notifications. It never shows anything
/// while a child is using the app: notifications go out only when the app
/// moves to the background (or at the time the parent chose, and only while
/// the app is in the background).
class NotificationCenter {
  NotificationCenter(this._ref);

  final Ref _ref;

  NotificationSettings get _settings =>
      _ref.read(appSettingsProvider).notifications;
  NotificationState get _state => _ref.read(notificationStateProvider);
  LocalNotificationService get _service =>
      _ref.read(localNotificationServiceProvider);

  Map<StoryId, int> get _totals {
    final Map<StoryId, int> totals = <StoryId, int>{};
    for (final StoryCompletion c in _ref.read(storyHistoryProvider)) {
      totals[c.story] = (totals[c.story] ?? 0) + 1;
    }
    return totals;
  }

  /// A story was finished: prepare its notification. Nothing is shown now.
  Future<void> storyCompleted(StoryCompletion completion) async {
    if (!_settings.enabled) return;
    await _ref
        .read(notificationStateProvider.notifier)
        .update(
          (NotificationState s) =>
              s.copyWith(pending: <StoryCompletion>[...s.pending, completion]),
        );
  }

  /// What would be delivered next, if anything.
  NotificationPlan? preview() {
    return NotificationPlanner.plan(
      now: _ref.read(clockProvider)(),
      settings: _settings,
      state: _state,
      totalsByStory: _totals,
    );
  }

  Future<void>? _backgrounding;

  /// The app moved to the background: deliver now, or hand the notification
  /// to the system for the time the parent set (after quiet hours).
  ///
  /// Leaving the app reports both `hidden` and `paused`, so this is called
  /// twice in a row; a call made while one is still running joins it instead
  /// of delivering the same notification a second time.
  Future<void> appBackgrounded() {
    return _backgrounding ??= _deliverOrArm().whenComplete(
      () => _backgrounding = null,
    );
  }

  Future<void> _deliverOrArm() async {
    if (_state.armedFor != null) return; // already handed to the system
    final DateTime now = _ref.read(clockProvider)();
    final NotificationPlan? plan = preview();
    if (plan == null) return;
    final NotificationStateNotifier state = _ref.read(
      notificationStateProvider.notifier,
    );
    if (!plan.deliverAt.isAfter(now)) {
      await _service.showNow(plan.content);
      await state.update(
        (NotificationState s) => s.copyWith(
          pending: s.pending.sublist(plan.covers),
          lastDelivered: now,
          clearArmed: true,
        ),
      );
    } else {
      await _service.schedule(plan.deliverAt, plan.content);
      await state.update(
        (NotificationState s) =>
            s.copyWith(armedFor: plan.deliverAt, armedCount: plan.covers),
      );
    }
  }

  /// The app is in the foreground again (or just started): a notification that
  /// was scheduled and has not fired is withdrawn, so a child using the app is
  /// never disturbed; one that already fired is remembered as delivered.
  Future<void> appForegrounded() async {
    final DateTime? armedFor = _state.armedFor;
    if (armedFor == null) return;
    final DateTime now = _ref.read(clockProvider)();
    final NotificationStateNotifier state = _ref.read(
      notificationStateProvider.notifier,
    );
    if (!armedFor.isAfter(now)) {
      final int count = _state.armedCount.clamp(0, _state.pending.length);
      await state.update(
        (NotificationState s) => s.copyWith(
          pending: s.pending.sublist(count),
          lastDelivered: armedFor,
          clearArmed: true,
        ),
      );
    } else {
      await _service.cancelScheduled();
      await state.update((NotificationState s) => s.copyWith(clearArmed: true));
    }
  }

  /// A parent agreed to notifications: ask the system for permission (only
  /// here) and switch them on if it was granted.
  Future<bool> enable() async {
    final bool granted = await _service.requestPermission();
    if (!granted) return false;
    await _ref
        .read(appSettingsProvider.notifier)
        .update(
          (AppSettings s) => s.copyWith(
            notifications: s.notifications.copyWith(enabled: true),
          ),
        );
    return true;
  }

  /// A parent switched notifications off: nothing waits or stays scheduled.
  Future<void> disable() async {
    await _ref
        .read(appSettingsProvider.notifier)
        .update(
          (AppSettings s) => s.copyWith(
            notifications: s.notifications.copyWith(enabled: false),
          ),
        );
    await _service.cancelScheduled();
    await _ref
        .read(notificationStateProvider.notifier)
        .update(
          (NotificationState s) =>
              s.copyWith(pending: const <StoryCompletion>[], clearArmed: true),
        );
  }
}

final notificationCenterProvider = Provider<NotificationCenter>(
  NotificationCenter.new,
);

/// Whether an adult has passed the check for this visit to the parent area.
/// It is closed again as soon as the area is left.
final parentSessionProvider = NotifierProvider<ParentSession, bool>(
  ParentSession.new,
);

class ParentSession extends Notifier<bool> {
  int _screens = 0;

  @override
  bool build() => false;

  /// An adult passed the check.
  void open() => state = true;

  /// A parent screen appeared. The visit stays open while at least one is
  /// showing, so moving between parent screens never closes it.
  void enter() => _screens++;

  /// A parent screen went away. The visit closes with the last one.
  void leave() {
    if (_screens > 0) _screens--;
    if (_screens == 0) state = false;
  }
}
