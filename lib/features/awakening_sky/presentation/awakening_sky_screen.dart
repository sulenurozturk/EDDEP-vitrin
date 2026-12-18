import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';

import '../domain/awakening_phase.dart';
import '../domain/sky_timeline.dart';
import 'controllers/awakening_sky_controller.dart';
import 'painting/foreground_flowers_painter.dart';
import 'painting/meadow_painter.dart';
import 'painting/scene_layout.dart';
import 'painting/sky_painter.dart';
import 'providers/awakening_sky_providers.dart';
import 'widgets/lila_character.dart';
import 'widgets/touch_flower.dart';

/// Scene 1 – the sky wakes up, the camera glides down and Lila says hello.
///
/// This drawn scene is also the last fallback of the opening when no film can
/// be played, so it must lead on by itself: once Lila has invited the child,
/// the first touch on the flower opens the map after Lila's little hop.
class AwakeningSkyScreen extends ConsumerStatefulWidget {
  const AwakeningSkyScreen({super.key, this.onOpenMap});

  /// Called to leave for the map; defaults to the map journey route.
  final VoidCallback? onOpenMap;

  /// How long Lila celebrates the touch before the map opens.
  static const Duration leaveAfterTouch = Duration(seconds: 3);

  @override
  ConsumerState<AwakeningSkyScreen> createState() => _AwakeningSkyScreenState();
}

class _AwakeningSkyScreenState extends ConsumerState<AwakeningSkyScreen>
    with TickerProviderStateMixin {
  late final AnimationController _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  late final AnimationController _light = AnimationController(vsync: this);

  late bool _reduceMotion;
  late SkyTimeline _timeline;
  bool _initialised = false;
  Timer? _leaveTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;

    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _timeline = SkyTimeline.of(reduceMotion: _reduceMotion);

    _light.duration = _timeline.dawn;
    _light.forward();
    if (!_reduceMotion) _cycle.repeat();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(awakeningSkyControllerProvider.notifier)
          .start(reduceMotion: _reduceMotion);
    });
  }

  /// A touch always makes Lila hop; after her invitation it also leads on.
  void _touchFlower() {
    ref.read(awakeningSkyControllerProvider.notifier).touchFlower();
    if (_leaveTimer != null) return; // already on the way to the map
    final AwakeningPhase phase = ref.read(awakeningSkyControllerProvider).phase;
    if (!phase.isAtLeast(AwakeningPhase.flowerReady)) return;
    _leaveTimer = Timer(AwakeningSkyScreen.leaveAfterTouch, _openMap);
  }

  void _openMap() {
    if (!mounted) return;
    (widget.onOpenMap ?? () => context.go(AppRoutes.mapJourney))();
  }

  @override
  void dispose() {
    _leaveTimer?.cancel();
    _cycle.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AwakeningSkyState scene = ref.watch(awakeningSkyControllerProvider);

    return Scaffold(
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final Size size = constraints.biggest;
          final SceneLayout layout = SceneLayout.from(size);
          final bool descended = scene.phase.isAtLeast(
            AwakeningPhase.descending,
          );
          final bool greeting = scene.phase.isAtLeast(AwakeningPhase.greeting);
          final bool flowerVisible = scene.phase.isAtLeast(
            AwakeningPhase.flowerPrompt,
          );

          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: ExcludeSemantics(
                  child: _Camera(
                    size: size,
                    descended: descended,
                    duration: _timeline.descent,
                    child: _SceneBackdrop(
                      size: size,
                      layout: layout,
                      light: _light,
                      cycle: _cycle,
                      moving: !_reduceMotion,
                      lila: LilaCharacter(
                        height: layout.lilaHeight,
                        cycle: _cycle,
                        moving: !_reduceMotion,
                        greeting: greeting,
                        speaking: scene.isSpeaking,
                        celebrations: scene.flowerTouches,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left:
                    layout.flowerHeadCenter.dx -
                    layout.flowerHeadDiameter * 0.95,
                top: layout.flowerHeadCenter.dy - layout.flowerHeadDiameter,
                width: layout.flowerHeadDiameter * 1.9,
                bottom: 0,
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    return TouchFlower(
                      headDiameter: layout.flowerHeadDiameter,
                      height: box.maxHeight,
                      visible: flowerVisible,
                      appearDuration: _timeline.flowerAppear,
                      cycle: _cycle,
                      moving: !_reduceMotion,
                      onTouch: _touchFlower,
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Slides the two-viewport-tall scene up so the view seems to glide down.
class _Camera extends StatelessWidget {
  const _Camera({
    required this.size,
    required this.descended,
    required this.duration,
    required this.child,
  });

  final Size size;
  final bool descended;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: size.width,
        maxWidth: size.width,
        minHeight: size.height * 2,
        maxHeight: size.height * 2,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: descended ? 1 : 0),
          duration: duration,
          curve: Curves.easeInOutCubic,
          builder: (BuildContext context, double t, Widget? child) {
            return Transform.translate(
              offset: Offset(0, -size.height * t),
              child: child,
            );
          },
          child: child,
        ),
      ),
    );
  }
}

/// Sky, meadow, Lila and foreground flowers on a canvas two viewports tall.
class _SceneBackdrop extends StatelessWidget {
  const _SceneBackdrop({
    required this.size,
    required this.layout,
    required this.light,
    required this.cycle,
    required this.moving,
    required this.lila,
  });

  final Size size;
  final SceneLayout layout;
  final Animation<double> light;
  final Animation<double> cycle;
  final bool moving;
  final Widget lila;

  static const Color _duskTint = Color(0xFF8E88C8);

  @override
  Widget build(BuildContext context) {
    final Size scene = Size(size.width, size.height * 2);
    final double lilaWidth = LilaCharacter.widthFor(layout.lilaHeight);

    return SizedBox.fromSize(
      size: scene,
      child: Stack(
        children: <Widget>[
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[light, cycle]),
              builder: (BuildContext context, Widget? _) => CustomPaint(
                size: scene,
                painter: SkyPainter(
                  light: light.value,
                  cycle: cycle.value,
                  moving: moving,
                ),
              ),
            ),
          ),
          const RepaintBoundary(
            child: CustomPaint(size: Size.infinite, painter: MeadowPainter()),
          ),
          Positioned(
            left: layout.lilaCenter.dx - lilaWidth / 2,
            top: size.height + layout.lilaCenter.dy - layout.lilaHeight / 2,
            child: lila,
          ),
          AnimatedBuilder(
            animation: cycle,
            builder: (BuildContext context, Widget? _) => CustomPaint(
              size: scene,
              painter: ForegroundFlowersPainter(
                groundY: size.height + layout.groundY,
                lilaHeight: layout.lilaHeight,
                cycle: moving ? cycle.value : 0,
              ),
            ),
          ),
          // Pre-dawn tint that melts away with the morning light.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: light,
                builder: (BuildContext context, Widget? _) => ColoredBox(
                  color: _duskTint.withValues(alpha: 0.4 * (1 - light.value)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
