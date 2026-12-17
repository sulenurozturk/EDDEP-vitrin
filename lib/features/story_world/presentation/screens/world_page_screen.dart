import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../shared/narration/narrator.dart';
import '../../../../shared/widgets/art_stage.dart';
import '../../../awakening_sky/domain/services/speech_service.dart';
import '../../../awakening_sky/presentation/providers/awakening_sky_providers.dart';
import '../../domain/story.dart';
import '../../domain/story_scripts.dart';
import '../../domain/story_world.dart';
import '../../domain/voice_lines.dart';
import '../painting/world_art.dart';
import '../providers/story_providers.dart';
import '../state/story_player_state.dart';
import '../widgets/memory_badge.dart';

/// The page of one world: three big picture doors to its stories. The world's
/// illustration is scenery; the doors, the home button and the memories
/// button are real touch areas over it.
class WorldPageScreen extends ConsumerStatefulWidget {
  const WorldPageScreen({super.key, required this.world});

  final StoryWorld world;

  @override
  ConsumerState<WorldPageScreen> createState() => _WorldPageScreenState();
}

class _WorldPageScreenState extends ConsumerState<WorldPageScreen>
    with SingleTickerProviderStateMixin {
  static const String _question = MapScript.worldQuestion;

  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  Narrator? _narrator;

  /// True from a door touch until the story it opened is closed again.
  bool _navigating = false;
  bool _initialised = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!_reduceMotion) _glow.repeat(reverse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_ask(const Duration(milliseconds: 1000)));
    });
  }

  @override
  void dispose() {
    _narrator?.dispose();
    _glow.dispose();
    super.dispose();
  }

  Future<void> _ask(Duration delay) async {
    final SpeechService speech = ref.read(speechServiceProvider);
    final Narrator narrator = _narrator ??= Narrator(
      (String text) => speech.speak(text, pitch: Speaker.lila.pitch),
      speech.stop,
    );
    unawaited(narrator.cancel());
    final int token = narrator.begin();
    if (!await narrator.wait(token, delay)) return;
    await narrator.say(token, _question);
  }

  Future<void> _open(StoryPortal portal) async {
    // A second touch while the first is still opening must not push twice.
    // The flag only covers the moment until the story is on top; after that
    // this page is no longer current. (It is not held across the push: a
    // story that leaves with `go` never completes the push's future.)
    if (_navigating || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _navigating = true;
    final Future<void> pushed;
    try {
      await _narrator?.cancel();
      if (!mounted) return;
      pushed = context.push<void>(
        AppRoutes.storyLocation(
          StoryRun(portal.story, chapter: portal.chapter),
        ),
      );
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) => _navigating = false);
    }
    await pushed;
    if (mounted) unawaited(_ask(const Duration(milliseconds: 600)));
  }

  void _openMemories() {
    final Set<StoryId> earned = ref.read(storyMemoryProvider);
    unawaited(
      showDialog<void>(
        context: context,
        barrierColor: const Color(0x66000000),
        builder: (BuildContext context) =>
            _MemoryShelf(world: widget.world, earned: earned),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(speechServiceProvider);
    final StoryWorld world = widget.world;
    final List<StoryPortal> portals = StoryScripts.portalsOf(world);
    final List<Rect> doors = WorldArt.portalsOf(world);

    return Scaffold(
      backgroundColor: WorldArt.edgesOf(world).first,
      body: ArtStage(
        asset: WorldArt.assetOf(world),
        edgeColors: WorldArt.edgesOf(world),
        builder: (BuildContext context, ArtFrame frame) {
          Rect area(Rect r) => frame.rel(r.left, r.top, r.right, r.bottom);
          return Stack(
            children: <Widget>[
              ArtHotspot(
                rect: area(WorldArt.homeOf(world)),
                label: 'Haritaya dön',
                radius: 40,
                onTap: () => context.go(AppRoutes.map),
              ),
              ArtHotspot(
                rect: area(WorldArt.memoriesOf(world)),
                label: 'Anılarım',
                radius: 40,
                onTap: _openMemories,
              ),
              for (int i = 0; i < portals.length; i++)
                ArtHotspot(
                  rect: area(doors[i]),
                  label: portals[i].label,
                  glow: _reduceMotion ? null : _glow,
                  onTap: () => unawaited(_open(portals[i])),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The memories of one world: earned ones glow, the others wait faded.
class _MemoryShelf extends StatelessWidget {
  const _MemoryShelf({required this.world, required this.earned});

  final StoryWorld world;
  final Set<StoryId> earned;

  @override
  Widget build(BuildContext context) {
    final List<StoryId> stories = <StoryId>[
      for (final StoryId id in StoryId.values)
        if (id.world == world) id,
    ];
    return Dialog(
      backgroundColor: const Color(0xEEFFF8EE),
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(36)),
      child: Semantics(
        label: 'Anılarım',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).pop(),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 20,
              runSpacing: 20,
              children: <Widget>[
                for (final StoryId id in stories)
                  Semantics(
                    label:
                        '${id.title}${earned.contains(id) ? '' : ' henüz kazanılmadı'}',
                    child: MemoryBadge(
                      story: id,
                      size: 96,
                      earned: earned.contains(id),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
