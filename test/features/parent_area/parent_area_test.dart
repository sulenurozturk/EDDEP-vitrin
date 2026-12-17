import 'package:eddep/app/app_shell.dart';
import 'package:eddep/app/router/app_router.dart';
import 'package:eddep/app/router/app_routes.dart';
import 'package:eddep/core/settings/age_group.dart';
import 'package:eddep/core/settings/app_settings.dart';
import 'package:eddep/core/settings/settings_providers.dart';
import 'package:eddep/core/settings/settings_repository.dart';
import 'package:eddep/core/utils/clock.dart';
import 'package:eddep/features/awakening_sky/presentation/providers/awakening_sky_providers.dart';
import 'package:eddep/features/parent_area/data/preferences_adult_gate_repository.dart';
import 'package:eddep/features/parent_area/domain/adult_gate_repository.dart';
import 'package:eddep/features/parent_area/domain/adult_gate_state.dart';
import 'package:eddep/features/parent_area/presentation/providers/parent_providers.dart';
import 'package:eddep/features/parent_area/presentation/widgets/adult_gate.dart';
import 'package:eddep/features/parent_area/presentation/screens/parent_history_screen.dart';
import 'package:eddep/features/parent_area/presentation/screens/parent_home_screen.dart';
import 'package:eddep/features/parent_area/presentation/widgets/parent_door.dart';
import 'package:eddep/features/story_world/data/preferences_story_history_repository.dart';
import 'package:eddep/features/story_world/data/shared_preferences_story_memory_repository.dart';
import 'package:eddep/features/story_world/domain/story_completion.dart';
import 'package:eddep/features/story_world/domain/story_world.dart';
import 'package:eddep/features/story_world/presentation/providers/story_providers.dart';
import 'package:eddep/features/story_world/presentation/screens/story_map_screen.dart';
import 'package:eddep/features/story_world/presentation/screens/story_player_screen.dart';
import 'package:eddep/features/story_world/presentation/screens/world_page_screen.dart';
import 'package:eddep/features/story_world/presentation/state/story_player_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/fake_intro_video.dart';
import '../../support/fake_notification_service.dart';
import '../../support/fake_story_audio.dart';
import '../../support/scene_fakes.dart';

class _App {
  _App(this.router, this.notifications, this.settings, this.history);

  final GoRouter router;
  final FakeNotificationService notifications;
  final InMemorySettingsRepository settings;
  final InMemoryStoryHistoryRepository history;
}

DateTime _now = DateTime(2026, 9, 30, 12);

Future<_App> _pump(
  WidgetTester tester, {
  String location = AppRoutes.map,
  List<StoryCompletion> history = const <StoryCompletion>[],
  AppSettings settings = const AppSettings(),
  Size size = const Size(600, 1300),
  AdultGateRepository? gateRepository,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _now = DateTime(2026, 9, 30, 12);
  final GoRouter router = createAppRouter(initialLocation: location);
  final FakeNotificationService notifications = FakeNotificationService();
  final InMemorySettingsRepository settingsRepository =
      InMemorySettingsRepository(settings);
  final InMemoryStoryHistoryRepository historyRepository =
      InMemoryStoryHistoryRepository(history);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        speechServiceProvider.overrideWithValue(FakeSpeech()),
        sceneAudioServiceProvider.overrideWithValue(FakeAudio()),
        storyAudioServiceProvider.overrideWithValue(FakeStoryAudio()),
        // Without a film the earlier painted map is shown.
        journeyVideoPlaybackProvider.overrideWithValue(
          FakeIntroVideo(canPlay: false),
        ),
        storyMemoryRepositoryProvider.overrideWithValue(
          InMemoryStoryMemoryRepository(<StoryId>{
            for (final StoryCompletion c in history) c.story,
          }),
        ),
        storyHistoryRepositoryProvider.overrideWithValue(historyRepository),
        settingsRepositoryProvider.overrideWithValue(settingsRepository),
        localNotificationServiceProvider.overrideWithValue(notifications),
        clockProvider.overrideWithValue(() => _now),
        adultGateRepositoryProvider.overrideWithValue(
          gateRepository ?? InMemoryAdultGateRepository(),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pump();
  return _App(router, notifications, settingsRepository, historyRepository);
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

ProviderContainer _container(WidgetTester tester, Type screen) =>
    ProviderScope.containerOf(tester.element(find.byType(screen)));

/// Holds the small parent symbol on the map for [hold].
Future<void> _holdDoor(WidgetTester tester, Duration hold) async {
  final TestGesture gesture = await tester.startGesture(
    tester.getCenter(find.byType(ParentDoor)),
  );
  await _advance(tester, hold);
  await gesture.up();
  await _advance(tester, const Duration(milliseconds: 400));
}

/// Reads the multiplication in the open adult check and returns its answer.
int _challenge(WidgetTester tester) {
  final RegExp pattern = RegExp(r'(\d+) × (\d+) = \?');
  final Text question = tester
      .widgetList<Text>(find.byType(Text))
      .firstWhere((Text t) => pattern.hasMatch(t.data ?? ''));
  final RegExpMatch match = pattern.firstMatch(question.data!)!;
  return int.parse(match[1]!) * int.parse(match[2]!);
}

/// Types [value] on the number pad and confirms it.
Future<void> _typeAnswer(WidgetTester tester, int value) async {
  for (final String digit in '$value'.split('')) {
    await tester.tap(find.byKey(ValueKey<String>('gate-key-$digit')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const ValueKey<String>('gate-key-ok')));
}

/// Types an answer that is certainly wrong for the open question.
Future<void> _typeWrongAnswer(WidgetTester tester) async {
  await _typeAnswer(tester, _challenge(tester) + 1);
  await _advance(tester, const Duration(milliseconds: 400));
}

Future<void> _openParentArea(WidgetTester tester) async {
  await _holdDoor(tester, const Duration(milliseconds: 2200));
  await _typeAnswer(tester, _challenge(tester));
  await _advance(tester, const Duration(milliseconds: 600));
}

void main() {
  group('reaching the parent area', () {
    testWidgets(
      'only a long press on the small map symbol plus a correct answer opens it',
      (tester) async {
        await _pump(tester);
        expect(find.byType(ParentDoor), findsOneWidget);

        // A tap, or a press that ends early, opens nothing.
        await tester.tap(find.byType(ParentDoor));
        await _advance(tester, const Duration(seconds: 1));
        expect(find.text('Yetişkin doğrulaması'), findsNothing);
        await _holdDoor(tester, const Duration(milliseconds: 1200));
        expect(find.text('Yetişkin doğrulaması'), findsNothing);

        // The full hold asks an adult to solve something a young child cannot.
        await _holdDoor(tester, const Duration(milliseconds: 2200));
        expect(find.text('Yetişkin doğrulaması'), findsOneWidget);
        expect(find.byType(ParentHomeScreen), findsNothing);

        // The answer is typed on a number pad; there is nothing to guess from.
        expect(find.byKey(const ValueKey<String>('gate-key-7')), findsOneWidget);
        expect(find.textContaining('çarpmanın sonucunu yazın'), findsOneWidget);
        await _typeAnswer(tester, _challenge(tester));
        await _advance(tester, const Duration(seconds: 1));

        expect(find.byType(ParentHomeScreen), findsOneWidget);
        expect(find.text('Ebeveyn Alanı'), findsOneWidget);
        await _unmount(tester);
      },
    );

    testWidgets('the door can be reached with an assistive long-press action', (
      tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await _pump(tester);
      final SemanticsNode node = tester.getSemantics(
        find.bySemanticsLabel('Ebeveyn alanı. Açmak için basılı tutun.'),
      );
      expect(node.flagsCollection.isButton, isTrue);
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.longPress),
        isTrue,
      );
      await _unmount(tester);
      semantics.dispose();
    });

    testWidgets(
      'wrong answers do not open it; too many make it rest for a minute',
      (tester) async {
        await _pump(tester);
        await _holdDoor(tester, const Duration(milliseconds: 2200));
        for (int attempt = 0; attempt < 2; attempt++) {
          await _typeWrongAnswer(tester);
          expect(find.byType(ParentHomeScreen), findsNothing);
          expect(find.textContaining('çarpmanın sonucunu yazın'), findsOneWidget);
        }
        // The third mistake makes the check rest, calmly, in the same dialog.
        await _typeWrongAnswer(tester);
        expect(find.byType(ParentHomeScreen), findsNothing);
        expect(find.textContaining('Biraz sonra tekrar deneyin'), findsOneWidget);
        expect(find.textContaining('yaklaşık 1 dakika'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('gate-key-7')), findsNothing);
        await tester.tap(find.text('Vazgeç'));
        await _advance(tester, const Duration(milliseconds: 400));

        // Still resting a little later.
        _now = _now.add(const Duration(seconds: 30));
        await _holdDoor(tester, const Duration(milliseconds: 2200));
        expect(find.textContaining('Biraz sonra tekrar deneyin'), findsOneWidget);
        await tester.tap(find.text('Vazgeç'));
        await _advance(tester, const Duration(milliseconds: 400));

        // After the minute the check works again.
        _now = _now.add(const Duration(minutes: 2));
        await _holdDoor(tester, const Duration(milliseconds: 2200));
        expect(find.textContaining('çarpmanın sonucunu yazın'), findsOneWidget);
        await _unmount(tester);
      },
    );

    testWidgets('a rest saved earlier still holds after the app restarts', (
      tester,
    ) async {
      await _pump(
        tester,
        gateRepository: InMemoryAdultGateRepository(
          AdultGateState(
            locks: 1,
            lockedUntil: DateTime(2026, 9, 30, 12, 4),
          ),
        ),
      );
      await _holdDoor(tester, const Duration(milliseconds: 2200));
      expect(find.textContaining('Biraz sonra tekrar deneyin'), findsOneWidget);
      expect(find.textContaining('yaklaşık 4 dakika'), findsOneWidget);
      expect(find.byType(ParentHomeScreen), findsNothing);
      await _unmount(tester);
    });

    testWidgets('the number pad keys are labelled and large enough', (
      tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await _pump(tester);
      await _holdDoor(tester, const Duration(milliseconds: 2200));
      expect(find.bySemanticsLabel('Rakam 5'), findsOneWidget);
      expect(find.bySemanticsLabel('Son rakamı sil'), findsOneWidget);
      expect(find.bySemanticsLabel('Cevabı onayla'), findsOneWidget);
      for (final String key in <String>['0', '5', '9', 'delete', 'ok']) {
        final Size size = tester.getSize(
          find.byKey(ValueKey<String>('gate-key-$key')),
        );
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }
      await _unmount(tester);
      semantics.dispose();
    });

    testWidgets('cancelling leaves the map as it was', (tester) async {
      await _pump(tester);
      await _holdDoor(tester, const Duration(milliseconds: 2200));
      await tester.tap(find.text('Vazgeç'));
      await _advance(tester, const Duration(milliseconds: 400));
      expect(find.byType(StoryMapScreen), findsOneWidget);
      expect(find.byType(ParentHomeScreen), findsNothing);
      await _unmount(tester);
    });

    testWidgets(
      'going straight to the parent address without the check leads back to the map',
      (tester) async {
        final _App app = await _pump(tester, location: AppRoutes.parent);
        await _advance(tester, const Duration(seconds: 2));
        expect(find.byType(ParentHomeScreen), findsNothing);
        expect(app.router.state.uri.path, AppRoutes.map);
        await _unmount(tester);
      },
    );

    testWidgets('the parent area closes again when it is left', (tester) async {
      final _App app = await _pump(tester);
      await _openParentArea(tester);
      expect(
        _container(tester, ParentHomeScreen).read(parentSessionProvider),
        isTrue,
      );

      await tester.tap(find.byTooltip('Çocuk alanına dön'));
      await _advance(tester, const Duration(seconds: 2));
      expect(find.byType(StoryMapScreen), findsOneWidget);
      expect(
        _container(tester, StoryMapScreen).read(parentSessionProvider),
        isFalse,
      );

      // Going back to the parent address needs the check again.
      app.router.go(AppRoutes.parent);
      await _advance(tester, const Duration(seconds: 2));
      expect(find.byType(ParentHomeScreen), findsNothing);
      await _unmount(tester);
    });

    testWidgets(
      'going back from the history returns to the parent screen, then to the map',
      (tester) async {
        await _pump(tester);
        await _openParentArea(tester);
        await tester.tap(find.text('Tamamlanan hikâyeler'));
        await _advance(tester, const Duration(seconds: 1));
        expect(find.byType(ParentHistoryScreen), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await _advance(tester, const Duration(seconds: 1));

        // Not a blank screen: the parent settings are still there and usable.
        expect(find.byType(ParentHomeScreen), findsOneWidget);
        expect(find.text('Yaş grubu'), findsOneWidget);
        expect(
          _container(tester, ParentHomeScreen).read(parentSessionProvider),
          isTrue,
        );

        await tester.tap(find.byTooltip('Çocuk alanına dön'));
        await _advance(tester, const Duration(seconds: 2));
        expect(find.byType(StoryMapScreen), findsOneWidget);
        expect(
          _container(tester, StoryMapScreen).read(parentSessionProvider),
          isFalse,
        );
        await _unmount(tester);
      },
    );

    testWidgets(
      'the system back gesture from the parent screen also returns to the map',
      (tester) async {
        await _pump(tester);
        await _openParentArea(tester);
        await tester.binding.handlePopRoute();
        await _advance(tester, const Duration(seconds: 2));
        expect(find.byType(StoryMapScreen), findsOneWidget);
        expect(find.byType(ParentHomeScreen), findsNothing);
        await _unmount(tester);
      },
    );

    testWidgets(
      'no parent controls appear in the children\'s worlds or stories',
      (tester) async {
        final SemanticsHandle semantics = tester.ensureSemantics();
        final _App app = await _pump(
          tester,
          location: AppRoutes.worldPage(StoryWorld.kindness),
        );
        await _advance(tester, const Duration(seconds: 1));
        expect(find.byType(WorldPageScreen), findsOneWidget);
        expect(find.byType(ParentDoor), findsNothing);
        expect(find.bySemanticsLabel(RegExp('Ebeveyn')), findsNothing);
        expect(find.bySemanticsLabel(RegExp('Ayar')), findsNothing);

        app.router.go(AppRoutes.storyLocation(const StoryRun(StoryId.kite)));
        await _advance(tester, const Duration(seconds: 2));
        expect(find.byType(StoryPlayerScreen), findsOneWidget);
        expect(find.byType(ParentDoor), findsNothing);
        expect(find.bySemanticsLabel(RegExp('Ebeveyn')), findsNothing);
        await _unmount(tester);
        semantics.dispose();
      },
    );
  });

  group('settings screen', () {
    testWidgets('the age group is chosen and kept', (tester) async {
      final _App app = await _pump(tester);
      await _openParentArea(tester);

      expect(find.text('3–4 yaş'), findsOneWidget);
      await tester.tap(find.text('5–6 yaş'));
      await _advance(tester, const Duration(milliseconds: 400));

      expect(
        _container(tester, ParentHomeScreen).read(appSettingsProvider).ageGroup,
        AgeGroup.fiveToSix,
      );
      expect(
        app.settings.load().ageGroup,
        AgeGroup.fiveToSix,
        reason: 'saved on the device',
      );
      await _unmount(tester);
    });

    testWidgets('speech, songs and ambience have separate volume controls', (
      tester,
    ) async {
      final _App app = await _pump(tester);
      await _openParentArea(tester);

      final Finder sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(3));
      expect(find.text('Lila’nın konuşması'), findsOneWidget);
      expect(find.text('Şarkılar'), findsOneWidget);
      expect(find.text('Ortam sesleri'), findsOneWidget);

      await tester.drag(sliders.at(0), const Offset(-120, 0));
      await tester.pump();
      await tester.drag(sliders.at(2), const Offset(-1000, 0));
      await tester.pump();

      final AppSettings settings = _container(
        tester,
        ParentHomeScreen,
      ).read(appSettingsProvider);
      expect(settings.speechVolume, lessThan(1));
      expect(settings.songVolume, 1, reason: 'songs were not touched');
      expect(settings.ambienceVolume, 0);
      expect(app.settings.load().ambienceVolume, 0);
      await _unmount(tester);
    });

    testWidgets('reduced motion is a setting of its own', (tester) async {
      await _pump(tester);
      await _openParentArea(tester);
      await tester.ensureVisible(find.text('Hareketi azalt'));
      await tester.tap(find.text('Hareketi azalt'));
      await _advance(tester, const Duration(milliseconds: 400));
      expect(
        _container(
          tester,
          ParentHomeScreen,
        ).read(appSettingsProvider).reduceMotion,
        isTrue,
      );
      await _unmount(tester);
    });

    testWidgets('notifications ask permission only after the parent agrees', (
      tester,
    ) async {
      final _App app = await _pump(tester);
      await _openParentArea(tester);
      await tester.ensureVisible(find.text('Hikâye bildirimleri'));
      expect(
        app.notifications.permissionRequests,
        0,
        reason: 'nothing asked so far',
      );

      // Declining keeps everything off.
      await tester.tap(find.text('Hikâye bildirimleri'));
      await _advance(tester, const Duration(milliseconds: 400));
      expect(find.text('Bildirimleri açalım mı?'), findsOneWidget);
      expect(find.textContaining('Günde en fazla bir bildirim'), findsWidgets);
      await tester.tap(find.text('Vazgeç'));
      await _advance(tester, const Duration(milliseconds: 400));
      expect(app.notifications.permissionRequests, 0);
      expect(
        _container(
          tester,
          ParentHomeScreen,
        ).read(appSettingsProvider).notifications.enabled,
        isFalse,
      );

      // Agreeing asks the system once and switches them on.
      await tester.tap(find.text('Hikâye bildirimleri'));
      await _advance(tester, const Duration(milliseconds: 400));
      await tester.tap(find.text('İzin iste ve aç'));
      await _advance(tester, const Duration(milliseconds: 600));
      expect(app.notifications.permissionRequests, 1);
      expect(
        _container(
          tester,
          ParentHomeScreen,
        ).read(appSettingsProvider).notifications.enabled,
        isTrue,
      );

      // The quiet hours and the delivery time can now be set.
      await tester.ensureVisible(find.text('Sessiz saatler'));
      expect(find.text('Sessiz saatler'), findsOneWidget);
      expect(find.text('21:00'), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
      expect(find.text('Örnek bildirim'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('quiet hours and delivery mode can be changed', (tester) async {
      final _App app = await _pump(
        tester,
        settings: const AppSettings(
          notifications: NotificationSettings(enabled: true),
        ),
      );
      await _openParentArea(tester);
      await tester.ensureVisible(find.text('Belirli saatte'));
      await tester.tap(find.text('Belirli saatte'));
      await _advance(tester, const Duration(milliseconds: 400));
      expect(
        app.settings.load().notifications.deliveryMode,
        DeliveryMode.atTime,
      );
      expect(find.text('19:00'), findsOneWidget);

      await tester.ensureVisible(find.text('Sessiz saatler'));
      await tester.tap(find.text('Sessiz saatler'));
      await _advance(tester, const Duration(milliseconds: 400));
      expect(app.settings.load().notifications.quietEnabled, isFalse);
      await _unmount(tester);
    });

    testWidgets(
      'switching notifications off asks nothing and clears the plan',
      (tester) async {
        final _App app = await _pump(
          tester,
          settings: const AppSettings(
            notifications: NotificationSettings(enabled: true),
          ),
        );
        await _openParentArea(tester);
        await tester.ensureVisible(find.text('Hikâye bildirimleri'));
        await tester.tap(find.text('Hikâye bildirimleri'));
        await _advance(tester, const Duration(milliseconds: 500));
        expect(app.settings.load().notifications.enabled, isFalse);
        expect(app.notifications.permissionRequests, 0);
        await _unmount(tester);
      },
    );

    testWidgets('every section fits a small phone without overflowing', (
      tester,
    ) async {
      await _pump(
        tester,
        size: const Size(360, 740),
        settings: const AppSettings(
          ageGroup: AgeGroup.fiveToSix,
          notifications: NotificationSettings(
            enabled: true,
            deliveryMode: DeliveryMode.atTime,
          ),
        ),
      );
      await _openParentArea(tester);
      for (final String title in <String>[
        'Yaş grubu',
        'Ses',
        'Hareket',
        'Bildirimler',
        'Örnek bildirim',
      ]) {
        await tester.ensureVisible(find.text(title));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
      'the screen is plain: no Lila, no pictures of the children\'s world',
      (tester) async {
        await _pump(tester);
        await _openParentArea(tester);
        expect(find.byType(Image), findsNothing);
        expect(
          find.textContaining('mikrofon'),
          findsOneWidget,
          reason: 'says what is not used',
        );
        await _unmount(tester);
      },
    );
  });

  group('history', () {
    testWidgets('finished stories are shown with their picture, newest first', (
      tester,
    ) async {
      await _pump(
        tester,
        history: <StoryCompletion>[
          StoryCompletion(StoryId.kite, DateTime(2026, 9, 29, 10)),
          StoryCompletion(StoryId.picnic, DateTime(2026, 9, 30, 9)),
          StoryCompletion(StoryId.kite, DateTime(2026, 9, 30, 11, 5)),
        ],
      );
      await _openParentArea(tester);
      await tester.tap(find.text('Tamamlanan hikâyeler'));
      await _advance(tester, const Duration(seconds: 1));

      expect(find.byType(ParentHistoryScreen), findsOneWidget);
      expect(find.text('Uçurtma'), findsOneWidget);
      expect(find.text('Piknik'), findsOneWidget);
      expect(find.textContaining('2 kez tamamlandı'), findsOneWidget);
      expect(find.textContaining('30.09.2026 11:05'), findsOneWidget);
      expect(find.byType(Image), findsWidgets, reason: 'illustrated');
      expect(
        tester.getTopLeft(find.text('Uçurtma')).dy,
        lessThan(tester.getTopLeft(find.text('Piknik')).dy),
        reason: 'the most recent one is first',
      );
      await _unmount(tester);
    });

    testWidgets('an empty history says so', (tester) async {
      await _pump(tester);
      await _openParentArea(tester);
      await tester.tap(find.text('Tamamlanan hikâyeler'));
      await _advance(tester, const Duration(seconds: 1));
      expect(
        find.textContaining('Henüz tamamlanan hikâye yok'),
        findsOneWidget,
      );
      await _unmount(tester);
    });

    testWidgets(
      'replaying opens the story in the children\'s world, with the parent area closed behind it',
      (tester) async {
        await _pump(
          tester,
          history: <StoryCompletion>[
            StoryCompletion(StoryId.prayer, DateTime(2026, 9, 30, 9)),
          ],
        );
        await _openParentArea(tester);
        await tester.tap(find.text('Tamamlanan hikâyeler'));
        await _advance(tester, const Duration(seconds: 1));

        await tester.tap(find.text('Yeniden oynat'));
        await _advance(tester, const Duration(seconds: 2));
        expect(find.byType(StoryPlayerScreen), findsOneWidget);
        expect(find.byType(ParentHistoryScreen), findsNothing);
        expect(
          _container(tester, StoryPlayerScreen).read(parentSessionProvider),
          isFalse,
        );

        // Backing out from the story leads to the world, never to the parent area.
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await _advance(tester, const Duration(seconds: 2));
        expect(find.byType(WorldPageScreen), findsOneWidget);
        expect(find.byType(ParentHistoryScreen), findsNothing);
        await _unmount(tester);
      },
    );

    testWidgets('finishing a story adds it to the history', (tester) async {
      final _App app = await _pump(
        tester,
        location: AppRoutes.storyLocation(const StoryRun(StoryId.prayer)),
      );
      final ProviderContainer container = _container(tester, StoryPlayerScreen);
      const StoryRun run = StoryRun(StoryId.prayer);
      for (
        int i = 0;
        i < 600 && container.read(storyPlayerProvider(run)).dock?.id != 'view';
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      container.read(storyPlayerProvider(run).notifier).pick('stars');
      for (
        int i = 0;
        i < 1500 && !container.read(storyPlayerProvider(run)).finished;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final List<StoryCompletion> history = container.read(
        storyHistoryProvider,
      );
      expect(history.map((StoryCompletion c) => c.story), <StoryId>[
        StoryId.prayer,
      ]);
      expect(history.single.completedAt, _now);
      expect(app.history.load(), hasLength(1), reason: 'saved on the device');
      await _unmount(tester);
    });
  });

  group('app shell', () {
    Future<ProviderContainer> shell(
      WidgetTester tester, {
      AppSettings settings = const AppSettings(),
      required void Function(bool disableAnimations) onMotion,
      FakeNotificationService? service,
    }) async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            InMemorySettingsRepository(settings),
          ),
          localNotificationServiceProvider.overrideWithValue(
            service ?? FakeNotificationService(),
          ),
          storyHistoryRepositoryProvider.overrideWithValue(
            InMemoryStoryHistoryRepository(),
          ),
          clockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: AppShell(
              child: Builder(
                builder: (BuildContext context) {
                  onMotion(MediaQuery.disableAnimationsOf(context));
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      return container;
    }

    testWidgets('the parents\' reduced-motion setting reaches every screen', (
      tester,
    ) async {
      bool? motionOff;
      final ProviderContainer container = await shell(
        tester,
        onMotion: (bool v) => motionOff = v,
      );
      expect(motionOff, isFalse);

      await container
          .read(appSettingsProvider.notifier)
          .update((AppSettings s) => s.copyWith(reduceMotion: true));
      await tester.pump();
      expect(motionOff, isTrue);
    });

    testWidgets(
      'the system setting still wins when the parents\' setting is off',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        bool? motionOff;
        await shell(tester, onMotion: (bool v) => motionOff = v);
        expect(motionOff, isTrue);
      },
    );

    testWidgets(
      'a finished story is reported only when the app goes to the background',
      (tester) async {
        final FakeNotificationService service = FakeNotificationService();
        final ProviderContainer container = await shell(
          tester,
          settings: const AppSettings(
            notifications: NotificationSettings(enabled: true),
          ),
          onMotion: (_) {},
          service: service,
        );

        await container
            .read(storyHistoryProvider.notifier)
            .record(StoryId.kite);
        await tester.pump();
        expect(service.shown, isEmpty, reason: 'the child is still playing');

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(
          service.shown,
          isEmpty,
          reason: 'a passing interruption is not leaving',
        );

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await tester.pump();
        await tester.pump();
        expect(service.shown, hasLength(1));
        expect(service.shown.single.body, contains('Uçurtma'));
      },
    );

    testWidgets(
      'a scheduled notification is withdrawn when the child comes back',
      (tester) async {
        _now = DateTime(2026, 9, 30, 22);
        final FakeNotificationService service = FakeNotificationService();
        final ProviderContainer container = await shell(
          tester,
          settings: const AppSettings(
            notifications: NotificationSettings(enabled: true),
          ),
          onMotion: (_) {},
          service: service,
        );
        await container
            .read(storyHistoryProvider.notifier)
            .record(StoryId.picnic);
        await tester.pump();

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        await tester.pump();
        expect(
          service.scheduled.single.$1,
          DateTime(2026, 10, 1, 8),
          reason: 'after the quiet hours',
        );

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump();
        expect(service.scheduled, isEmpty);
      },
    );

    testWidgets('with notifications off nothing is ever shown', (tester) async {
      final FakeNotificationService service = FakeNotificationService();
      final ProviderContainer container = await shell(
        tester,
        onMotion: (_) {},
        service: service,
      );
      await container.read(storyHistoryProvider.notifier).record(StoryId.kite);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump();
      expect(service.shown, isEmpty);
      expect(service.scheduled, isEmpty);
      expect(service.permissionRequests, 0);
    });
  });
}
