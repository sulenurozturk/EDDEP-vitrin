import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/awakening_sky/presentation/opening_film_screen.dart';
import '../../features/awakening_sky/presentation/awakening_sky_screen.dart';
import '../../features/good_behavior_world/presentation/good_behavior_world_screen.dart';
import '../../features/nature_world/presentation/nature_world_screen.dart';
import '../../features/parent_area/presentation/screens/parent_history_screen.dart';
import '../../features/parent_area/presentation/screens/parent_home_screen.dart';
import '../../features/prayer_garden/presentation/prayer_garden_screen.dart';
import '../../features/story_world/domain/story_scripts.dart';
import '../../features/story_world/domain/story_world.dart';
import '../../features/story_world/presentation/screens/story_islands_screen.dart';
import '../../features/story_world/presentation/screens/story_map_screen.dart';
import '../../features/story_world/presentation/screens/story_player_screen.dart';
import '../../features/story_world/presentation/screens/world_page_screen.dart';
import '../../features/story_world/presentation/state/story_player_state.dart';
import '../../features/world_map/presentation/world_map_screen.dart';
import 'app_routes.dart';

/// A calm cross-fade between screens. With reduced motion the new screen
/// simply appears.
Page<void> _calmPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 700),
    reverseTransitionDuration: const Duration(milliseconds: 700),
    transitionsBuilder:
        (
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child,
        ) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeInOut,
            ),
            child: child,
          );
        },
  );
}

StoryWorld? _worldNamed(String? name) {
  for (final StoryWorld world in StoryWorld.values) {
    if (world.name == name) return world;
  }
  return null;
}

StoryId? _storyNamed(String? name) {
  for (final StoryId story in StoryId.values) {
    if (story.name == name) return story;
  }
  return null;
}

/// Builds the route table. Feature routes can be registered here as they are
/// built. A factory (rather than only a global) keeps tests independent.
GoRouter createAppRouter({
  String initialLocation = AppRoutes.opening,
}) => GoRouter(
  initialLocation: initialLocation,
  routes: <RouteBase>[
    // The opening: the filmed awakening scene. Touching its flower leads to
    // the map.
    GoRoute(
      path: AppRoutes.opening,
      name: 'awakening-cinema',
      pageBuilder: (BuildContext context, GoRouterState state) =>
          const NoTransitionPage<void>(child: OpeningFilmScreen()),
    ),
    // The map of four worlds, a world's page and its stories.
    GoRoute(
      path: AppRoutes.map,
      name: 'story-map',
      pageBuilder: (BuildContext context, GoRouterState state) => _calmPage(
        state,
        // The opening continues in the journey film; every later visit shows
        // the map of worlds itself.
        state.uri.queryParameters['journey'] == '1'
            ? const StoryIslandsScreen()
            : const StoryMapScreen(),
      ),
      routes: <RouteBase>[
        GoRoute(
          path: 'world/:world',
          name: 'world-page',
          redirect: (BuildContext context, GoRouterState state) =>
              _worldNamed(state.pathParameters['world']) == null
              ? AppRoutes.map
              : null,
          pageBuilder: (BuildContext context, GoRouterState state) => _calmPage(
            state,
            WorldPageScreen(world: _worldNamed(state.pathParameters['world'])!),
          ),
          routes: <RouteBase>[
            GoRoute(
              path: 'story/:story',
              name: 'story',
              redirect: (BuildContext context, GoRouterState state) =>
                  _storyNamed(state.pathParameters['story']) == null
                  ? AppRoutes.map
                  : null,
              pageBuilder: (BuildContext context, GoRouterState state) {
                final StoryId story = _storyNamed(
                  state.pathParameters['story'],
                )!;
                // A chapter outside the story (an old or hand-typed link)
                // starts at the nearest real chapter instead of crashing.
                final int lastChapter =
                    StoryScripts.of(story).chapters.length - 1;
                final int chapter =
                    (int.tryParse(state.uri.queryParameters['chapter'] ?? '') ??
                            0)
                        .clamp(0, lastChapter);
                return _calmPage(
                  state,
                  // One screen per run: going on to the next story starts it.
                  StoryPlayerScreen(
                    key: ValueKey<StoryRun>(StoryRun(story, chapter: chapter)),
                    run: StoryRun(story, chapter: chapter),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    ),
    // The parent area: separate, plain and protected. It is opened only from a
    // small symbol on the map after a long press and an adult check.
    GoRoute(
      path: AppRoutes.parent,
      name: 'parent',
      pageBuilder: (BuildContext context, GoRouterState state) =>
          const MaterialPage<void>(child: ParentHomeScreen()),
      routes: <RouteBase>[
        GoRoute(
          path: 'history',
          name: 'parent-history',
          pageBuilder: (BuildContext context, GoRouterState state) =>
              const MaterialPage<void>(child: ParentHistoryScreen()),
        ),
      ],
    ),
    // The earlier three-island map with its activity cards, kept intact.
    GoRoute(
      path: AppRoutes.classicMap,
      name: 'classic-map',
      pageBuilder: (BuildContext context, GoRouterState state) =>
          _calmPage(state, const WorldMapScreen()),
      routes: <RouteBase>[
        GoRoute(
          path: 'world/nature',
          name: 'nature-world',
          pageBuilder: (BuildContext context, GoRouterState state) =>
              _calmPage(state, const NatureWorldScreen()),
        ),
        GoRoute(
          path: 'world/good-behavior',
          name: 'good-behavior-world',
          pageBuilder: (BuildContext context, GoRouterState state) =>
              _calmPage(state, const GoodBehaviorWorldScreen()),
        ),
        GoRoute(
          path: 'world/prayer-garden',
          name: 'prayer-garden',
          pageBuilder: (BuildContext context, GoRouterState state) =>
              _calmPage(state, const PrayerGardenScreen()),
        ),
      ],
    ),
    // The earlier opening scene drawn in code, kept intact.
    GoRoute(
      path: AppRoutes.awakeningSky,
      name: 'awakening-sky',
      pageBuilder: (BuildContext context, GoRouterState state) =>
          const NoTransitionPage<void>(child: AwakeningSkyScreen()),
    ),
  ],
);

/// The app's router.
final GoRouter appRouter = createAppRouter();
