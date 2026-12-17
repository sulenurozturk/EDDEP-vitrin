import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/settings/settings_providers.dart';
import 'core/settings/settings_repository.dart';
import 'features/awakening_sky/data/preferences_opening_seen_repository.dart';
import 'features/awakening_sky/presentation/providers/awakening_sky_providers.dart';
import 'features/parent_area/data/preferences_adult_gate_repository.dart';
import 'features/parent_area/data/preferences_notification_state_repository.dart';
import 'features/parent_area/presentation/providers/parent_providers.dart';
import 'features/parent_area/presentation/widgets/adult_gate.dart';
import 'features/story_world/data/preferences_story_history_repository.dart';
import 'features/story_world/data/shared_preferences_story_memory_repository.dart';
import 'features/story_world/presentation/providers/story_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _goFullScreen();
  final SharedPreferences? preferences = await _openPreferences();
  runApp(
    ProviderScope(
      overrides: [
        // Everything the app remembers lives on this device only. If the
        // device refuses a store, the app still starts and remembers for this
        // run.
        if (preferences != null) ...[
          storyMemoryRepositoryProvider.overrideWithValue(
            SharedPreferencesStoryMemoryRepository(preferences),
          ),
          storyHistoryRepositoryProvider.overrideWithValue(
            PreferencesStoryHistoryRepository(preferences),
          ),
          settingsRepositoryProvider.overrideWithValue(
            PreferencesSettingsRepository(preferences),
          ),
          notificationStateRepositoryProvider.overrideWithValue(
            PreferencesNotificationStateRepository(preferences),
          ),
          openingSeenRepositoryProvider.overrideWithValue(
            PreferencesOpeningSeenRepository(preferences),
          ),
          adultGateRepositoryProvider.overrideWithValue(
            PreferencesAdultGateRepository(preferences),
          ),
        ],
      ],
      child: const EddepApp(),
    ),
  );
}

/// Phones and tablets show the app on the whole screen, without the status
/// and navigation bars (they only appear for a moment when swiped for).
Future<void> _goFullScreen() async {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return;
  }
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  } catch (_) {
    // The app still works with the bars showing.
  }
}

Future<SharedPreferences?> _openPreferences() async {
  try {
    return await SharedPreferences.getInstance();
  } catch (_) {
    return null;
  }
}
