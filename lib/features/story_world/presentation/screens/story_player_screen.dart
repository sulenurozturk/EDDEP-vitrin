import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../shared/widgets/calm_loop.dart';
import '../../domain/story_step.dart';
import '../../domain/story_world.dart';
import '../controllers/story_player_controller.dart';
import '../painting/world_art.dart';
import '../providers/story_providers.dart';
import '../state/story_player_state.dart';
import '../widgets/film_spots.dart';
import '../widgets/memory_badge.dart';
import '../widgets/speaker_portrait.dart';
import '../widgets/story_option_button.dart';
import '../widgets/story_stage_view.dart';

/// Plays one story: a picture, Lila's and her friends' voices, big pictures to
/// touch, and at the end the memory that is added to the map.
class StoryPlayerScreen extends ConsumerStatefulWidget {
  const StoryPlayerScreen({super.key, required this.run});

  final StoryRun run;

  @override
  ConsumerState<StoryPlayerScreen> createState() => _StoryPlayerScreenState();
}

class _StoryPlayerScreenState extends ConsumerState<StoryPlayerScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(storyPlayerProvider(widget.run).notifier).start();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A locked or backgrounded phone must not carry on for the child: the story
  /// waits where it is and no choice is made until the app is back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (!mounted) return;
    // `inactive` (notification shade, an incoming-call banner) is only a
    // glance away: the story waits only once the app is really out of sight.
    switch (lifecycle) {
      case AppLifecycleState.resumed:
        _controller.resume();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _controller.pause();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  StoryPlayerController get _controller =>
      ref.read(storyPlayerProvider(widget.run).notifier);

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.worldPage(widget.run.story.world));
    }
  }

  /// Opens the story this one invites to, if it does.
  VoidCallback? _next() {
    final StoryId? next = widget.run.story.following;
    if (next == null) return null;
    return () => context.go(AppRoutes.storyLocation(StoryRun(next)));
  }

  @override
  Widget build(BuildContext context) {
    final StoryPlayerState state = ref.watch(storyPlayerProvider(widget.run));
    final StoryWorld world = widget.run.story.world;
    final Widget clipView = ref.watch(storyClipServiceProvider).buildView();

    return Scaffold(
      backgroundColor: const Color(0xFF2A2440),
      body: CalmLoop(
        builder: (BuildContext context, Animation<double> cycle, bool moving) {
          return Stack(
            children: <Widget>[
              Positioned.fill(child: _Backdrop(world: world)),
              SafeArea(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    return _Composition(
                      size: box.biggest,
                      run: widget.run,
                      state: state,
                      clipView: clipView,
                      cycle: cycle,
                      moving: moving,
                      onPick: _controller.pick,
                      onReplay: () => _controller.restart(),
                      onMap: () => context.go(AppRoutes.map),
                      onNext: _next(),
                    );
                  },
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: _RoundButton(
                    icon: Icons.arrow_back_rounded,
                    label: 'Geri dön',
                    size: 60,
                    onTap: _leave,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The world's illustration, softly blurred, as atmosphere behind the story.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.world});

  final StoryWorld world;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Image.asset(WorldArt.assetOf(world), fit: BoxFit.cover),
            ),
            const ColoredBox(color: Color(0x552A2440)),
          ],
        ),
      ),
    );
  }
}

class _Composition extends StatelessWidget {
  const _Composition({
    required this.size,
    required this.run,
    required this.state,
    required this.clipView,
    required this.cycle,
    required this.moving,
    required this.onPick,
    required this.onReplay,
    required this.onMap,
    required this.onNext,
  });

  final Size size;
  final StoryRun run;
  final StoryPlayerState state;

  /// The film clip that plays over the picture (empty when none plays).
  final Widget clipView;
  final Animation<double> cycle;
  final bool moving;
  final void Function(String optionId) onPick;
  final VoidCallback onReplay;
  final VoidCallback onMap;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final double w = size.width;
    final double h = size.height;
    final bool wide = w > h * 1.1;
    const double pad = 14;
    const double top = 72;

    // Films are portrait: their story fills the whole height like a phone
    // screen (centered on wide windows), with the touch pictures at the bottom.
    final bool cinema = run.story.isCinematic;

    late Rect stage;
    late Rect dock;
    late Rect portrait;
    if (cinema) {
      // A window only a little wider than the film (a tablet held upright) is
      // filled by cropping a few percent at the top and bottom, so no strips
      // show at the sides.
      final double upright = h * 9 / 16;
      final bool fill = run.story.hasSoundtrack && w <= upright * 1.15;
      final double width = fill ? w : math.min(w, upright);
      stage = Rect.fromLTWH((w - width) / 2, 0, width, h);
      final double portraitSize = math.min(84.0, width * 0.2);
      portrait = Rect.fromLTWH(
        stage.right - portraitSize - 12,
        12,
        portraitSize,
        portraitSize,
      );
      final double dockHeight = math.min(190.0, h * 0.24);
      dock = Rect.fromLTWH(
        stage.left + pad,
        h - dockHeight - pad,
        width - 2 * pad,
        dockHeight,
      );
    } else if (wide) {
      final double side = math.min(h - pad - 8, w * 0.52);
      stage = Rect.fromLTWH(pad + 8, (h - side) / 2 + 20, side, side - 20);
      final double portraitSize = math.min(96.0, side * 0.24);
      portrait = Rect.fromLTWH(
        stage.right + pad,
        pad + 8,
        portraitSize,
        portraitSize,
      );
      dock = Rect.fromLTRB(
        stage.right + pad,
        portrait.bottom + pad,
        w - pad,
        h - pad,
      );
    } else {
      final double side = math.min(w - 2 * pad, (h - top) * 0.52);
      stage = Rect.fromLTWH((w - side) / 2, top, side, side);
      final double portraitSize = math.min(112.0, side * 0.24);
      portrait = Rect.fromLTWH(
        stage.left + 6,
        stage.bottom - portraitSize * 0.4,
        portraitSize,
        portraitSize,
      );
      dock = Rect.fromLTRB(pad, portrait.bottom + pad * 0.6, w - pad, h - pad);
    }

    final StoryDock? asking = state.dock;
    final bool invited = !state.silent && !state.finished && asking != null;
    // Things in the film are touched where they are, not on buttons below.
    final bool inFilm =
        invited && asking.options.every((StoryOption o) => o.spot != null);
    final bool showDock = invited && !inFilm;

    return Stack(
      children: <Widget>[
        Positioned.fromRect(
          rect: stage,
          child: _StageFrame(
            framed: !cinema,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ExcludeSemantics(
                  child: StoryStageView(
                    story: run.story,
                    state: state,
                    cycle: cycle,
                    moving: moving,
                    film: clipView,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (inFilm)
          Positioned.fromRect(
            rect: stage,
            child: FilmSpots(
              dock: asking,
              cycle: cycle,
              moving: moving,
              onPick: onPick,
            ),
          ),
        if (state.finished)
          Positioned.fromRect(
            rect: stage,
            child: IgnorePointer(
              child: Center(
                child: _EarnedMemory(
                  story: run.story,
                  size: stage.width * 0.36,
                  animate: moving,
                ),
              ),
            ),
          ),
        if (!state.silent && state.speaker != null && !state.finished)
          Positioned.fromRect(
            rect: portrait,
            child: ExcludeSemantics(
              child: SpeakerPortrait(
                speaker: state.speaker!,
                speaking: state.isSpeaking,
                size: portrait.width,
                moving: moving,
              ),
            ),
          ),
        if (cinema && (showDock || state.finished))
          Positioned.fromRect(
            rect: Rect.fromLTRB(stage.left, dock.top - 28, stage.right, h),
            child: const IgnorePointer(child: _BottomScrim()),
          ),
        if (showDock)
          Positioned.fromRect(
            rect: dock,
            child: _Dock(dock: asking, moving: moving, onPick: onPick),
          ),
        if (state.finished)
          Positioned.fromRect(
            rect: dock,
            child: _FinishButtons(
              onMap: onMap,
              onReplay: onReplay,
              onNext: onNext,
            ),
          ),
      ],
    );
  }
}

/// A soft dark veil under the touch pictures so they read on any film frame.
class _BottomScrim extends StatelessWidget {
  const _BottomScrim();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x00000000), Color(0x66201A36)],
        ),
      ),
    );
  }
}

class _StageFrame extends StatelessWidget {
  const _StageFrame({required this.child, required this.framed});

  final Widget child;

  /// False for a full-screen film: no card border, no rounded corners.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    if (!framed) return ClipRect(child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        border: Border.all(color: const Color(0xCCFFFFFF), width: 4),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(32), child: child),
    );
  }
}

/// The touch invitation: big pictures, laid out as a calm grid.
class _Dock extends StatelessWidget {
  const _Dock({required this.dock, required this.moving, required this.onPick});

  final StoryDock dock;
  final bool moving;
  final void Function(String optionId) onPick;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final int n = dock.options.length;
        final int columns = n <= 3 ? n : (n == 4 ? 2 : 3);
        final int rows = (n / columns).ceil();
        const double gap = 14;
        final double size = math.max(
          72,
          math.min(
            math.min(
              (box.maxWidth - (columns - 1) * gap) / columns,
              (box.maxHeight - (rows - 1) * gap) / rows,
            ),
            170,
          ),
        );
        return Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (final StoryOption option in dock.options)
                StoryOptionButton(
                  option: option,
                  size: size,
                  used:
                      dock.mode == AskMode.sequence &&
                      dock.used.contains(option.id),
                  hinted: dock.hintOption == option.id,
                  enabled: dock.enabled,
                  moving: moving,
                  onTap: () => onPick(option.id),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _FinishButtons extends StatelessWidget {
  const _FinishButtons({
    required this.onMap,
    required this.onReplay,
    required this.onNext,
  });

  final VoidCallback onMap;
  final VoidCallback onReplay;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final VoidCallback? next = onNext;
        final double share = next == null ? 2.6 : 3.8;
        final double size = math.max(
          84,
          math.min(math.min(box.maxWidth / share, box.maxHeight), 140),
        );
        return Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 16,
            children: <Widget>[
              _RoundButton(
                icon: Icons.map_rounded,
                label: 'Haritaya dön',
                size: size,
                onTap: onMap,
              ),
              _RoundButton(
                icon: Icons.replay_rounded,
                label: 'Hikâyeyi tekrar oynat',
                size: size,
                onTap: onReplay,
              ),
              if (next != null)
                _RoundButton(
                  icon: Icons.arrow_forward_rounded,
                  label: 'Sonraki hikâye',
                  size: size,
                  onTap: next,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.size,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xEEFFFFFF),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Icon(icon, size: size * 0.5, color: const Color(0xFF8E6FD6)),
        ),
      ),
    );
  }
}

/// The memory the story just earned, popping in over the picture.
class _EarnedMemory extends StatelessWidget {
  const _EarnedMemory({
    required this.story,
    required this.size,
    required this.animate,
  });

  final StoryId story;
  final double size;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Yeni anı: ${story.title}',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: animate ? 0 : 1, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutBack,
        builder: (BuildContext context, double t, Widget? child) =>
            Transform.scale(scale: t.clamp(0.0, 1.2), child: child),
        child: MemoryBadge(story: story, size: size),
      ),
    );
  }
}
