import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../shared/widgets/art_stage.dart';
import '../domain/awakening_phase.dart';
import '../domain/cinematic_moments.dart';
import '../domain/services/intro_video_playback.dart';
import '../domain/services/scene_audio_service.dart';
import '../domain/sky_timeline.dart';
import 'awakening_sky_screen.dart';
import 'controllers/awakening_sky_controller.dart';
import 'painting/flower_effects_painter.dart';
import 'providers/awakening_sky_providers.dart';

/// The app's opening: the filmed "Uyanan Gökyüzü" sequence.
///
/// The film plays up to Lila's pointing pose, then holds while she speaks.
/// After she invites the child, touching the big flower plays the film's
/// glowing ending; then a luminous butterfly flies up and the view rises to
/// the map of worlds. If the film cannot be played on this device the drawn
/// [AwakeningSkyScreen] is shown instead.
class AwakeningCinemaScreen extends ConsumerStatefulWidget {
  const AwakeningCinemaScreen({super.key, this.onOpenMap});

  /// Opens the map. Defaults to navigating with the app's router.
  final VoidCallback? onOpenMap;

  @override
  ConsumerState<AwakeningCinemaScreen> createState() =>
      _AwakeningCinemaScreenState();
}

class _AwakeningCinemaScreenState extends ConsumerState<AwakeningCinemaScreen>
    with TickerProviderStateMixin {
  /// Where the big flower sits inside the film frame (fractions of the frame).
  static const Offset _flowerCentre = Offset(0.77, 0.585);
  static const Rect _flowerTapArea = Rect.fromLTRB(0.5, 0.5, 1.0, 0.8);

  late final AnimationController _backdropFade = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  late final AnimationController _hint = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  /// Warm light that carries the opening into the journey.
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: CinematicMoments.exitLight,
  );
  late final AnimationController _sparkles = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  bool _initialised = false;
  late bool _reduceMotion;
  bool _ready = false;
  bool _failed = false;
  bool _leaving = false;

  /// Lila's own talking film plays (with her voice) instead of the narration.
  bool _talkMode = false;
  bool _showTalk = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_boot());
    });
  }

  @override
  void dispose() {
    _backdropFade.dispose();
    _hint.dispose();
    _sparkles.dispose();
    _exit.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final IntroVideoPlayback video = ref.read(introVideoPlaybackProvider);
    final bool ok = await video.prepare();
    if (!mounted) return;
    if (!ok) {
      setState(() => _failed = true);
      return;
    }
    setState(() => _ready = true);
    final AwakeningSkyController scene = ref.read(
      awakeningSkyControllerProvider.notifier,
    );
    final IntroVideoPlayback talk = ref.read(talkVideoPlaybackProvider);
    final bool hasTalk = !_reduceMotion && await talk.prepare();
    if (!mounted) return;
    // Its first picture is ready before it is shown, so there is no empty
    // frame at the hand-over.
    if (hasTalk) await talk.showFrame(Duration.zero);
    if (!mounted) return;
    if (hasTalk) {
      await _playTalking(video, talk, scene);
      return;
    }
    if (_reduceMotion) {
      _backdropFade.value = 1;
      await video.showFrame(CinematicMoments.hold);
      scene.start(
        reduceMotion: true,
        timeline: SkyTimeline.cinematicReducedMotion,
      );
    } else {
      _backdropFade.forward();
      unawaited(video.playUntil(CinematicMoments.hold));
      scene.start(reduceMotion: false, timeline: SkyTimeline.cinematic);
    }
  }

  /// The opening with Lila's own voice: the awakening film plays up to her
  /// standing in the meadow, then the talking film takes over (same pose, her
  /// voice, no cut) and ends on her invitation. The first, unfinished "Bugün
  /// birlikte" of that film is skipped.
  Future<void> _playTalking(
    IntroVideoPlayback video,
    IntroVideoPlayback talk,
    AwakeningSkyController scene,
  ) async {
    _talkMode = true;
    _backdropFade.forward();
    // The dawn has its soft birds and wind as before; they give way to the
    // talking film's own sound when it takes over.
    final SceneAudioService audio = ref.read(sceneAudioServiceProvider);
    unawaited(audio.startAmbience());
    await video.playUntil(CinematicMoments.handover);
    if (!mounted || _leaving) return;
    unawaited(audio.duck(ducked: true));
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 1200), () {
        unawaited(audio.stop());
      }),
    );
    setState(() => _showTalk = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _leaving) return;
    await talk.playSegment(Duration.zero, CinematicMoments.talkCutFrom);
    if (!mounted || _leaving) return;
    await talk.playSegment(
      CinematicMoments.talkCutTo,
      CinematicMoments.talkEnd,
    );
    if (!mounted || _leaving) return;
    scene.markFlowerReady();
  }

  /// The child touched the flower: it glows for a moment and the story goes
  /// straight on in the opening journey (Lila jumps for joy, claps and runs
  /// through the forest). Further touches are ignored meanwhile.
  Future<void> _react() async {
    if (_leaving) return;
    _leaving = true;
    _sparkles.forward(from: 0);
    _hint.stop();
    final IntroVideoPlayback video = ref.read(introVideoPlaybackProvider);
    // The film answers the touch: the flower glows and Lila closes her eyes
    // and smiles. Then warm light takes over, so the journey (which is shot
    // closer to Lila) does not jump at the child. (After the talking film the
    // picture is already its last frame: the light follows at once.)
    if (_talkMode) {
      // Nothing to play: the talking film rests on the glowing flower.
    } else if (_reduceMotion) {
      await video.showFrame(CinematicMoments.reactionEnd);
    } else {
      await video.playSegment(
        CinematicMoments.hold,
        CinematicMoments.reactionEnd,
      );
    }
    if (!mounted) return;
    await _exit.forward(from: 0);
    if (!mounted) return;
    (widget.onOpenMap ?? () => context.go(AppRoutes.mapJourney))();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return AwakeningSkyScreen(onOpenMap: widget.onOpenMap);

    final AwakeningSkyState scene = ref.watch(awakeningSkyControllerProvider);
    final IntroVideoPlayback video = ref.watch(introVideoPlaybackProvider);
    final IntroVideoPlayback talk = ref.watch(talkVideoPlaybackProvider);
    ref.listen<int>(
      awakeningSkyControllerProvider.select(
        (AwakeningSkyState s) => s.flowerTouches,
      ),
      (int? previous, int next) {
        if (next > (previous ?? 0)) unawaited(_react());
      },
    );
    ref.listen<AwakeningPhase>(
      awakeningSkyControllerProvider.select((AwakeningSkyState s) => s.phase),
      (AwakeningPhase? previous, AwakeningPhase next) {
        if (next == AwakeningPhase.flowerReady && _talkMode) {
          // Lila has asked: the flower glows gently until it is touched.
          if (mounted && !_leaving) _hint.repeat();
        }
        if (next == AwakeningPhase.greeting && !_reduceMotion) {
          // The film is holding Lila's pose: show where to touch right away.
          Future<void>.delayed(const Duration(milliseconds: 1500), () {
            // The glow keeps pulsing gently until the child touches the flower.
            if (mounted && !_leaving) _hint.repeat();
          });
        }
      },
    );

    final bool flowerActive = scene.phase.isAtLeast(AwakeningPhase.greeting);

    return Scaffold(
      backgroundColor: const Color(0xFFB7B9DE),
      body: Semantics(
        container: true,
        label:
            'Sabah ışığında uyanan bir çayır. Lila çiçeklerin arasında el sallıyor.',
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final Size size = box.biggest;
            final double ratio = video.aspectRatio;
            double w = size.width;
            double h = w / ratio;
            if (h > size.height) {
              h = size.height;
              w = h * ratio;
            }
            final Rect frame = Rect.fromCenter(
              center: size.center(Offset.zero),
              width: w,
              height: h,
            );
            final Widget scene = Stack(
              children: <Widget>[
                Positioned.fill(child: _Backdrop(fade: _backdropFade)),
                Positioned.fromRect(
                  rect: frame,
                  // Its own layer: the overlays above repaint every frame and
                  // must not make the live video texture be redrawn with them.
                  child: RepaintBoundary(
                    child: ExcludeSemantics(
                      // The edges are blended with the backdrop by strips laid over
                      // the film, never by a mask around the video itself: a mask
                      // forces the live video texture through an offscreen layer
                      // on every frame, which made it flicker.
                      child: FeatheredFrame(
                        horizontal: false,
                        vertical: frame.height < size.height - 1,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            Image.asset(
                              'assets/images/awakening_poster.png',
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            ),
                            if (_ready) video.buildView(),
                            if (_showTalk) talk.buildView(),
                            if (frame.width < size.width - 1) ...<Widget>[
                              _EdgeBlend(
                                fade: _backdropFade,
                                left: true,
                                width: frame.width * 0.07,
                              ),
                              _EdgeBlend(
                                fade: _backdropFade,
                                left: false,
                                width: frame.width * 0.07,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: frame,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: Listenable.merge(<Listenable>[
                        _hint,
                        _sparkles,
                      ]),
                      builder: (BuildContext context, Widget? _) {
                        final Offset centre = Offset(
                          frame.width * _flowerCentre.dx,
                          frame.height * _flowerCentre.dy,
                        );
                        return Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            CustomPaint(
                              painter: FlowerGlowPainter(
                                centre: centre,
                                amount: math.sin(math.pi * _hint.value),
                              ),
                            ),
                            CustomPaint(
                              painter: FlowerSparklePainter(
                                centre: centre,
                                progress: _sparkles.value,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                _FlowerHotspot(
                  area: Rect.fromLTRB(
                    frame.left + frame.width * _flowerTapArea.left,
                    frame.top + frame.height * _flowerTapArea.top,
                    frame.left + frame.width * _flowerTapArea.right,
                    frame.top + frame.height * _flowerTapArea.bottom,
                  ),
                  active: flowerActive,
                  onTouch: ref
                      .read(awakeningSkyControllerProvider.notifier)
                      .touchFlower,
                ),
              ],
            );
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                scene,
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _exit,
                    builder: (BuildContext context, Widget? _) => ColoredBox(
                      color: const Color(
                        0xFFFFF3DC,
                      ).withValues(alpha: 0.96 * _exit.value),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A strip along one side of the film that fades from the backdrop (outside)
/// to clear (inside). The backdrop gradient only depends on the height, so a
/// full-height strip of it lines up exactly with the backdrop behind.
class _EdgeBlend extends StatelessWidget {
  const _EdgeBlend({
    required this.fade,
    required this.left,
    required this.width,
  });

  final Animation<double> fade;
  final bool left;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: 0,
      bottom: 0,
      width: width,
      child: IgnorePointer(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (Rect rect) => LinearGradient(
            begin: left ? Alignment.centerLeft : Alignment.centerRight,
            end: left ? Alignment.centerRight : Alignment.centerLeft,
            colors: const <Color>[Color(0xFFFFFFFF), Color(0x00FFFFFF)],
          ).createShader(rect),
          child: _Backdrop(fade: fade),
        ),
      ),
    );
  }
}

/// Soft sky-to-meadow gradient that fills the screen around the film when the
/// screen is not 9:16. Its colours were sampled from the film's left and right
/// edges and brighten with the morning light, so the film blends into it.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.fade});

  final Animation<double> fade;

  // Heights (fraction of the frame) at which the edge colours were sampled.
  static const List<double> _stops = <double>[
    0.03,
    0.2,
    0.38,
    0.47,
    0.55,
    0.65,
    0.8,
    0.97,
  ];

  static const List<Color> _dim = <Color>[
    Color(0xFF7A87AD),
    Color(0xFF98A3C3),
    Color(0xFFB2B0C0),
    Color(0xFFC9C0CA),
    Color(0xFFC5B3B4),
    Color(0xFF71707D),
    Color(0xFF323633),
    Color(0xFF181F14),
  ];

  static const List<Color> _bright = <Color>[
    Color(0xFFBABCCD),
    Color(0xFFDBCFCF),
    Color(0xFFEED7C2),
    Color(0xFFBBA398),
    Color(0xFFA68A6E),
    Color(0xFF655934),
    Color(0xFF716048),
    Color(0xFF3C3C1D),
  ];

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: fade,
        builder: (BuildContext context, Widget? _) {
          final double t = Curves.easeInOut.transform(fade.value);
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  for (int i = 0; i < _stops.length; i++)
                    Color.lerp(_dim[i], _bright[i], t)!,
                ],
                stops: _stops,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The invisible, generously sized touch area over the big flower.
class _FlowerHotspot extends StatelessWidget {
  const _FlowerHotspot({
    required this.area,
    required this.active,
    required this.onTouch,
  });

  final Rect area;
  final bool active;
  final VoidCallback onTouch;

  @override
  Widget build(BuildContext context) {
    return Positioned.fromRect(
      rect: area,
      child: Semantics(
        container: true,
        button: true,
        enabled: active,
        label: 'Büyük pembe çiçek',
        hint: 'Çiçeğe dokun',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: active ? onTouch : null,
        ),
      ),
    );
  }
}
