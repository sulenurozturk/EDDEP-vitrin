import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/art_stage.dart';

import '../../story_world/presentation/providers/story_providers.dart';
import '../../story_world/presentation/screens/story_map_screen.dart';
import '../../story_world/presentation/widgets/map_sky.dart';
import '../domain/opening_film_moments.dart';
import '../domain/services/intro_video_playback.dart';
import 'awakening_cinema_screen.dart';
import 'opening_film_edition.dart';
import 'painting/flower_effects_painter.dart';
import 'providers/awakening_sky_providers.dart';

/// The opening as one continuous film.
///
/// The film (dawn, Lila greeting and inviting the child, then, after the touch,
/// her joy, the butterfly, the forest and the floating islands) plays with its
/// own sound and no cut, fade or flash of any kind. The app only
///
/// - rests the film where Lila asks "Çiçeğe dokunur musun?", and lets the
///   flower glow softly,
/// - resumes it (no seek) when the child touches the flower, and
/// - hands over to the map page when the film ends on that same picture.
///
/// Without the film (or with reduced motion on a device that has it) the
/// earlier, assembled opening is shown instead.
class OpeningFilmScreen extends ConsumerStatefulWidget {
  const OpeningFilmScreen({super.key});

  @override
  ConsumerState<OpeningFilmScreen> createState() => _OpeningFilmScreenState();
}

class _OpeningFilmScreenState extends ConsumerState<OpeningFilmScreen>
    with TickerProviderStateMixin {
  late final AnimationController _hint;
  late final AnimationController _sparkles;

  bool _initialised = false;
  late bool _reduceMotion;
  late IntroVideoPlayback _film;
  OpeningFilmEdition _edition = OpeningFilmEdition.lilaWorld;
  ProviderSubscription<IntroVideoPlayback>? _classicKeepAlive;
  bool _ready = false;
  bool _failed = false;
  bool _waitingForTouch = false;
  bool _touched = false;
  bool _mapShown = false;
  bool _canSkip = false;

  @override
  void initState() {
    super.initState();
    _hint = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _sparkles = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _film = ref.read(openingFilmPlaybackProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_boot());
    });
  }

  @override
  void dispose() {
    _classicKeepAlive?.close();
    _hint.dispose();
    _sparkles.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    // Read first (fast, local): a skip is only offered after one full viewing.
    bool seen = false;
    try {
      seen = await ref.read(openingSeenRepositoryProvider).hasSeenOpening();
    } catch (_) {
      // Unknown counts as a first launch.
    }
    if (!mounted) return;
    bool ok = await _film.prepare();
    if (!mounted) return;
    if (!ok) {
      // The newest film is not there: the earlier one, with its own picture.
      _edition = OpeningFilmEdition.classic;
      _film = ref.read(classicOpeningFilmPlaybackProvider);
      // Auto-disposed: keep it for as long as this screen lives.
      _classicKeepAlive = ref.listenManual(
        classicOpeningFilmPlaybackProvider,
        (_, _) {},
      );
      ok = await _film.prepare();
      if (!mounted) return;
    }
    if (!ok) {
      setState(() => _failed = true);
      return;
    }
    // The map page is the last frame of the film that plays.
    ref.read(mapArtProvider.notifier).use(_edition.mapArt);
    if (_reduceMotion) {
      // No film for those who asked for less movement: straight to the map.
      _showMap();
      return;
    }
    // The map picture is the film's last frame: decode it now so the handover
    // never waits for it.
    unawaited(precacheImage(AssetImage(_edition.mapArt.asset), context));
    setState(() {
      _ready = true;
      _canSkip = seen;
    });
    await _film.playUntil(_edition.inviteAt);
    if (!mounted || _mapShown) return;
    setState(() => _waitingForTouch = true);
    unawaited(_hint.repeat());
  }

  /// The child touched the flower: the film simply goes on from where it
  /// rests.
  Future<void> _touch() async {
    if (!_waitingForTouch || _touched) return;
    _touched = true;
    _hint.stop();
    unawaited(_sparkles.forward(from: 0));
    await _film.playSegment(_edition.inviteAt, OpeningFilmMoments.playToEnd);
    if (!mounted || _mapShown) return;
    // Watched to the end: later launches may skip it.
    unawaited(ref.read(openingSeenRepositoryProvider).markOpeningSeen());
    // The film ended on the map picture: the live map page takes over without
    // any visible change.
    _showMap();
  }

  /// The grown-up chose to skip: straight to the map, like the film's end.
  void _skip() {
    if (_mapShown) return;
    _hint.stop();
    _showMap();
  }

  /// Hands over to the map and lets go of the film: its decoder is not needed
  /// under the map for the rest of the session.
  void _showMap() {
    setState(() {
      _mapShown = true;
      _canSkip = false;
    });
    _classicKeepAlive?.close();
    _classicKeepAlive = null;
    unawaited(_film.dispose());
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const AwakeningCinemaScreen();

    // Keeps the newest film's (auto-disposed) player alive while the film is
    // the picture; [_film] is the one that plays, the earlier film's after a
    // fallback. Once the map is shown the film is no longer watched, so it is
    // released.
    if (!_mapShown) ref.watch(openingFilmPlaybackProvider);
    final IntroVideoPlayback film = _film;
    final OpeningFilmEdition edition = _edition;

    return Scaffold(
      backgroundColor: const Color(0xFFE6C8CF),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final Size size = box.biggest;
          final double ratio = film.aspectRatio;
          // Same placement as the map page the film turns into: a screen only a
          // little wider than the film is filled by cropping a few percent at the
          // top and bottom, so no bars show at the sides.
          final Rect frame = ArtStage.fit(size, ratio, fillWidth: true);
          final Rect tap = Rect.fromLTRB(
            frame.left + frame.width * edition.flowerTapArea.left,
            frame.top + frame.height * edition.flowerTapArea.top,
            frame.left + frame.width * edition.flowerTapArea.right,
            frame.top + frame.height * edition.flowerTapArea.bottom,
          );
          return Stack(
            children: <Widget>[
              const Positioned.fill(child: MapSky()),
              Positioned.fromRect(
                rect: frame,
                // Its own layer: the glow above repaints without redrawing
                // the live film.
                child: RepaintBoundary(
                  child: ExcludeSemantics(
                    child: _ready && !_mapShown
                        ? film.buildView()
                        : const SizedBox(),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: frame,
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: Listenable.merge(<Listenable>[_hint, _sparkles]),
                    builder: (BuildContext context, Widget? _) {
                      final Offset centre = Offset(
                        frame.width * edition.flowerCentre.dx,
                        frame.height * edition.flowerCentre.dy,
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
              // The film's edges fade softly into the screen around it (strips laid
              // over the film, never a mask around the live video), like the map
              // page the film turns into.
              if (frame.width < size.width - 1) ...<Widget>[
                _EdgeFade(frame: frame, left: true),
                _EdgeFade(frame: frame, left: false),
              ],
              Positioned.fromRect(
                rect: tap,
                child: Semantics(
                  container: true,
                  button: true,
                  enabled: _waitingForTouch && !_touched,
                  label: 'Büyük pembe çiçek',
                  hint: 'Çiçeğe dokun',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _waitingForTouch && !_touched
                        ? () => unawaited(_touch())
                        : null,
                  ),
                ),
              ),
              if (_mapShown)
                Positioned.fill(
                  key: const ValueKey<String>('map'),
                  child: StoryMapScreen(introduced: edition.introducesMap),
                ),
              if (_canSkip && !_mapShown)
                Positioned(
                  top: 0,
                  right: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: _SkipButton(onSkip: _skip),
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

/// A small, calm "Geç" button in the top corner, away from the flower and the
/// child's main touch area.
class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.onSkip});

  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'Geç',
      hint: 'Açılış filmini atla',
      excludeSemantics: true,
      onTap: onSkip,
      child: GestureDetector(
        key: const ValueKey<String>('skip_opening'),
        behavior: HitTestBehavior.opaque,
        onTap: onSkip,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x4D27213C),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(
                  'Geç',
                  style: TextStyle(
                    color: Color(0xCCFFFFFF),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A soft strip along one side of the film that fades from the screen colour
/// to clear.
class _EdgeFade extends StatelessWidget {
  const _EdgeFade({required this.frame, required this.left});

  final Rect frame;
  final bool left;

  @override
  Widget build(BuildContext context) {
    final double width = frame.width * 0.07;
    return Positioned(
      left: left ? frame.left : frame.right - width,
      top: frame.top,
      width: width,
      height: frame.height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: left ? Alignment.centerLeft : Alignment.centerRight,
              end: left ? Alignment.centerRight : Alignment.centerLeft,
              colors: const <Color>[Color(0xFF27213C), Color(0x0027213C)],
            ),
          ),
        ),
      ),
    );
  }
}
