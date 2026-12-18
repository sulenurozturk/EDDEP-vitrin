import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../shared/narration/narrator.dart';
import '../../../../shared/widgets/art_stage.dart';
import '../../../awakening_sky/domain/services/speech_service.dart';
import '../../../awakening_sky/presentation/providers/awakening_sky_providers.dart';
import '../../../parent_area/presentation/widgets/parent_door.dart';
import '../../domain/story_scripts.dart';
import '../../domain/story_world.dart';
import '../../domain/voice_lines.dart';
import '../painting/living_scene.dart';
import '../painting/map_art.dart';
import '../painting/sky_island.dart';
import '../painting/world_art.dart';
import '../providers/story_providers.dart';
import '../state/story_player_state.dart';
import '../widgets/island_sky.dart';
import '../widgets/living_picture.dart';
import '../widgets/memory_badge.dart';

/// The map of worlds above the clouds, growing upwards: the child scrolls up to
/// reach more. Lila introduces the worlds; the child touches the island they
/// want to visit. Every island is open from the start, and finished stories
/// leave their memory on their island.
class StoryMapScreen extends ConsumerStatefulWidget {
  const StoryMapScreen({
    super.key,
    this.beforeIntroduction,
    this.onVisit,
    this.introduced = false,
  });

  /// The introduction has already been given (for example inside the opening
  /// film), so Lila does not speak it again.
  final bool introduced;

  /// Lila starts her introduction only after this completes (for example the
  /// opening song).
  final Future<void>? beforeIntroduction;

  /// Called when the child leaves for a world.
  final VoidCallback? onVisit;

  static const List<String> introduction = MapScript.introduction;
  static const String reminder = MapScript.reminder;

  @override
  ConsumerState<StoryMapScreen> createState() => _StoryMapScreenState();
}

class _StoryMapScreenState extends ConsumerState<StoryMapScreen> {
  Narrator? _narrator;

  /// True from a door touch until the page it opened is closed again.
  bool _navigating = false;
  bool _initialised = false;
  bool _reduceMotion = false;
  ScrollController? _scroll;
  double _startOffset = 0;
  final ValueNotifier<bool> _moreAbove = ValueNotifier<bool>(true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.introduced) {
        unawaited(
          _speak(
            StoryMapScreen.introduction,
            delay: const Duration(milliseconds: 1200),
            before: widget.beforeIntroduction,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _narrator?.dispose();
    _scroll?.dispose();
    _moreAbove.dispose();
    super.dispose();
  }

  Future<void> _speak(
    List<String> lines, {
    Duration delay = Duration.zero,
    Future<void>? before,
  }) async {
    final SpeechService speech = ref.read(speechServiceProvider);
    final Narrator narrator = _narrator ??= Narrator(
      (String text) => speech.speak(text, pitch: Speaker.lila.pitch),
      speech.stop,
    );
    unawaited(narrator.cancel());
    final int token = narrator.begin();
    if (before != null) await before;
    if (!await narrator.wait(token, delay)) return;
    for (final String line in lines) {
      if (!await narrator.say(token, line)) return;
    }
  }

  Future<void> _visit(StoryWorld world) async {
    // A second touch while the first is still opening must not push twice.
    // The flag only covers the moment until the new page is on top; after
    // that this page is no longer current. (It is not held across the push:
    // a story that leaves with `go` never completes the push's future.)
    if (_navigating || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _navigating = true;
    final Future<void> pushed;
    try {
      widget.onVisit?.call();
      await _narrator?.cancel();
      if (!mounted) return;
      final StoryId? direct = StoryScripts.directStoryOf(world);
      pushed = context.push<void>(
        direct == null
            ? AppRoutes.worldPage(world)
            : AppRoutes.storyLocation(StoryRun(direct)),
      );
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) => _navigating = false);
    }
    await pushed;
    if (mounted) {
      unawaited(
        _speak(const <String>[
          StoryMapScreen.reminder,
        ], delay: const Duration(milliseconds: 600)),
      );
    }
  }

  /// Starts where the film's picture sat, so the map takes over from the film
  /// without any visible change.
  ScrollController _controller(double startOffset) {
    return _scroll ??= ScrollController(initialScrollOffset: startOffset)
      ..addListener(() {
        if (_scroll!.offset > _startOffset + 24) _moreAbove.value = false;
      });
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the auto-disposing speech service alive while the map is open.
    ref.watch(speechServiceProvider);
    final Set<StoryId> memories = ref.watch(storyMemoryProvider);
    final MapArt art = ref.watch(mapArtProvider);
    // The islands above the picture, from the bottom up.
    final List<SkyIsland> islands = ref.watch(skyIslandsProvider);

    return Scaffold(
      backgroundColor: WorldArt.mapEdges.first,
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final Size size = box.biggest;
          final Rect fit = ArtStage.fit(size, ArtStage.aspect, fillWidth: true);
          final Size section = fit.size;
          final double total =
              section.height +
              IslandSky.heightFor(islands.length, section.width);
          // A picture a little taller than the screen is centred, like the film.
          _startOffset = math.max(0, section.height - size.height) / 2;
          final bool scrolls = islands.isNotEmpty;
          final double pad = math.max(0, (size.height - total) / 2);

          return Stack(
            children: <Widget>[
              Positioned.fill(
                // One even night sky behind the islands, so the picture below
                // joins it without an edge wherever the child has scrolled to.
                child: scrolls
                    ? const ColoredBox(color: IslandSky.horizon)
                    : const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: WorldArt.mapEdges,
                            stops: ArtStage.edgeStops,
                          ),
                        ),
                      ),
              ),
              Positioned.fill(
                child: SingleChildScrollView(
                  // The map grows upwards: the film's picture is at the bottom.
                  reverse: true,
                  controller: _controller(_startOffset),
                  physics: scrolls
                      ? const BouncingScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.symmetric(vertical: pad),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (scrolls)
                          IslandSky(
                            islands: islands,
                            width: section.width,
                            animate: !_reduceMotion,
                            onVisit: (StoryWorld w) => unawaited(_visit(w)),
                          ),
                        _MapSection(
                          art: art,
                          size: section,
                          screenWidth: size.width,
                          memories: memories,
                          animate: !_reduceMotion,
                          joinsSky: scrolls,
                          onVisit: (StoryWorld w) => unawaited(_visit(w)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (scrolls && !_reduceMotion)
                Positioned(
                  top: 24,
                  left: 0,
                  right: 0,
                  child: _MoreAbove(visible: _moreAbove),
                ),
              // A small, quiet way to the parent area: long press + adult check.
              Positioned.fromRect(
                rect: _doorRect(ArtFrame(fit, screen: Offset.zero & size)),
                child: const Center(child: ParentDoor()),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The map picture with its islands and the memories on them.
class _MapSection extends StatelessWidget {
  const _MapSection({
    required this.art,
    required this.size,
    required this.screenWidth,
    required this.memories,
    required this.animate,
    required this.joinsSky,
    required this.onVisit,
  });

  final MapArt art;
  final Size size;
  final double screenWidth;
  final Set<StoryId> memories;
  final bool animate;

  /// Whether the island sky continues above this picture.
  final bool joinsSky;
  final ValueChanged<StoryWorld> onVisit;

  @override
  Widget build(BuildContext context) {
    final ArtFrame frame = ArtFrame(Offset.zero & size);
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: ExcludeSemantics(
              child: FeatheredFrame(
                horizontal: size.width < screenWidth - 1,
                vertical: false,
                child: _LivingMap(art: art, animate: animate),
              ),
            ),
          ),
          if (joinsSky)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: size.height * 0.07,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        IslandSky.horizon,
                        IslandSky.horizon.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          for (final MapEntry<StoryWorld, Rect> island in art.islands.entries)
            ArtHotspot(
              rect: frame.rel(
                island.value.left,
                island.value.top,
                island.value.right,
                island.value.bottom,
              ),
              label: island.key.title,
              radius: 60,
              onTap: () => onVisit(island.key),
            ),
          for (final MapEntry<StoryId, Offset> memory in art.memories.entries)
            if (memories.contains(memory.key))
              _MemoryOnMap(
                frame: frame,
                story: memory.key,
                at: memory.value,
                animate: animate,
              ),
        ],
      ),
    );
  }
}

/// The map picture with its worlds moving.
class _LivingMap extends StatefulWidget {
  const _LivingMap({required this.art, required this.animate});

  final MapArt art;
  final bool animate;

  @override
  State<_LivingMap> createState() => _LivingMapState();
}

class _LivingMapState extends State<_LivingMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: LivingScene.period,
  );

  @override
  void initState() {
    super.initState();
    // Created here, so a map at rest never makes it while being disposed.
    _time.value = 0;
    if (widget.animate) _time.repeat();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LivingPicture(
      asset: widget.art.asset,
      scene: widget.art.scene,
      time: widget.animate ? _time : null,
    );
  }
}

/// A calm, bobbing arrow at the top: there is more map above. It goes away for
/// good once the child has scrolled.
class _MoreAbove extends StatefulWidget {
  const _MoreAbove({required this.visible});

  final ValueListenable<bool> visible;

  @override
  State<_MoreAbove> createState() => _MoreAboveState();
}

class _MoreAboveState extends State<_MoreAbove>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.visible,
          builder: (BuildContext context, bool show, Widget? child) {
            return AnimatedOpacity(
              opacity: show ? 1 : 0,
              duration: const Duration(milliseconds: 600),
              child: child,
            );
          },
          child: AnimatedBuilder(
            animation: _bob,
            builder: (BuildContext context, Widget? child) {
              final double t = Curves.easeInOut.transform(_bob.value);
              return Transform.translate(
                offset: Offset(0, -10 * t),
                child: child,
              );
            },
            child: const Icon(
              Icons.keyboard_double_arrow_up_rounded,
              size: 64,
              color: Color(0xCCFFFFFF),
            ),
          ),
        ),
      ),
    );
  }
}

/// The parent door sits in the screen's bottom corner even when the picture is
/// cropped a little at the top and bottom.
Rect _doorRect(ArtFrame frame) {
  final double w = frame.rect.width * 0.105;
  final double h = frame.rect.height * 0.06;
  return Rect.fromLTWH(
    frame.screen.right - w - frame.rect.width * 0.005,
    frame.screen.bottom - h - frame.rect.height * 0.005,
    w,
    h,
  );
}

class _MemoryOnMap extends StatelessWidget {
  const _MemoryOnMap({
    required this.frame,
    required this.story,
    required this.at,
    required this.animate,
  });

  final ArtFrame frame;
  final StoryId story;
  final Offset at;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final double size = frame.rect.width * 0.13;
    return Positioned(
      left: frame.rect.left + frame.rect.width * at.dx - size / 2,
      top: frame.rect.top + frame.rect.height * at.dy - size / 2,
      child: IgnorePointer(
        child: Semantics(
          label: 'Anı: ${story.title}',
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: animate ? 0 : 1, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutBack,
            builder: (BuildContext context, double t, Widget? child) =>
                Transform.scale(scale: t.clamp(0.0, 1.2), child: child),
            child: MemoryBadge(story: story, size: size),
          ),
        ),
      ),
    );
  }
}
