/**
 * WHAT: Grounded 3D-style Christmas characters on reserved snowy card ledges.
 * WHY: Feet, contact shadows, gait and clipped portals make movement purposeful;
 * the world must never float over reading, typing, navigation or mission buttons.
 * HOW: Draw bundled pose atlases in a clipped scenery strip, observe the existing
 * scroll viewport, and send resolved pointer/keyboard interactions to one engine.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'christmas_world_controller.dart';

class ChristmasWorldAtlas {
  ChristmasWorldAtlas(this.santa, this.friends, this.activities);
  final ui.Image santa, friends, activities;
  static Future<ChristmasWorldAtlas> load() async {
    Future<ui.Image> image(String key) async {
      final bytes = await rootBundle.load(key);
      final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    }

    final loaded = <ui.Image>[];
    try {
      // WHY: Decode the three small atlases together, once per visible page.
      final images = await Future.wait(
        [
          'assets/images/christmas/santa-poses.png',
          'assets/images/christmas/friends-poses.png',
          'assets/images/christmas/santa-activities.png',
        ].map((key) async {
          final result = await image(key);
          loaded.add(result);
          return result;
        }),
      );
      return ChristmasWorldAtlas(images[0], images[1], images[2]);
    } catch (_) {
      for (final image in loaded) {
        image.dispose();
      }
      rethrow;
    }
  }

  void dispose() {
    santa.dispose();
    friends.dispose();
    activities.dispose();
  }
}

class ChristmasWorldCard extends StatefulWidget {
  const ChristmasWorldCard({
    super.key,
    required this.world,
    required this.seed,
    required this.label,
    required this.atlas,
    required this.onSpeech,
  });
  final ChristmasWorldController world;
  final int seed;
  final String label;
  final ChristmasWorldAtlas? atlas;
  final ValueChanged<String> onSpeech;
  @override
  State<ChristmasWorldCard> createState() => _ChristmasWorldCardState();
}

class _ChristmasWorldCardState extends State<ChristmasWorldCard> {
  ScrollPosition? _scroll;
  bool _visible = false, _scheduled = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scroll) {
      _scroll?.removeListener(_probe);
      _scroll = position;
      _scroll?.addListener(_probe);
    }
    _probe();
  }

  void _probe() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final visible =
          TickerMode.of(context) &&
          top + box.size.height > 0 &&
          top < MediaQuery.sizeOf(context).height;
      if (_visible != visible) setState(() => _visible = visible);
      widget.world.register(widget.seed, widget.label, visible);
    });
  }

  @override
  void didUpdateWidget(ChristmasWorldCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.world != widget.world || oldWidget.seed != widget.seed) {
      oldWidget.world.unregister(oldWidget.seed);
      _probe();
    }
  }

  @override
  void dispose() {
    _scroll?.removeListener(_probe);
    widget.world.unregister(widget.seed);
    super.dispose();
  }

  void _tap(ChristmasActor actor, {bool twice = false}) {
    widget.onSpeech(widget.world.interact(actor.id, doubleTap: twice));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.world,
    builder: (context, _) {
      final world = widget.world;
      final actors = _visible
          ? world.inCard(widget.seed).take(2).toList()
          : <ChristmasActor>[];
      // WHY: Only the reserved ledge accepts character input. The rest of the
      // card keeps its original hit testing and single primary learning action.
      return ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              children: [
                const Positioned.fill(
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: CustomPaint(painter: _SnowLedgePainter()),
                    ),
                  ),
                ),
                for (final actor in actors)
                  if (widget.atlas != null) _actor(context, actor, width),
              ],
            );
          },
        ),
      );
    },
  );
  Widget _actor(BuildContext context, ChristmasActor actor, double width) {
    final world = widget.world;
    final size = actor.kind == 'santa'
        ? 100.0
        : actor.kind == 'elf'
        ? 83.0
        : 61.0;
    final center = actor.x * width;
    final activityFrame = world.activityFrame(actor);
    final motion = !world.paused && !world.reducedMotion;
    final step = actor.phase * math.pi * 7;
    final hop = motion && actor.kind == 'bunny' && actor.walking
        ? math.max(0.0, math.sin(step)) * 10
        : 0.0;
    // WHY: Feet stay on one shared ground plane. Only a hopping bunny leaves it;
    // its shadow remains on the snow and tightens on landing.
    final ground = 147.0;
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: center - size * .24,
            top: ground - 5,
            child: IgnorePointer(
              child: Container(
                width: size * .48,
                height: 7,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  color: const Color(
                    0xFF55748C,
                  ).withValues(alpha: .18 - hop * .005),
                  boxShadow: const [
                    BoxShadow(color: Color(0x2055748C), blurRadius: 5),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: center - size / 2,
            top: ground - size * .98 - hop,
            child: Semantics(
              button: true,
              label:
                  '${actor.kind == 'santa'
                      ? 'Santa'
                      : actor.kind == 'bunny'
                      ? 'Snowdrop the bunny'
                      : '${actor.id}, the ${actor.personality} elf'}, ${world.activityLabel(actor)}. Greet character.',
              child: Tooltip(
                message: actor.kind == 'santa'
                    ? 'Say hello to Santa'
                    : actor.kind == 'bunny'
                    ? 'Say hello to Snowdrop'
                    : 'Say hello to ${actor.id}',
                child: FocusableActionDetector(
                  mouseCursor: SystemMouseCursors.click,
                  shortcuts: const {
                    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
                    SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
                  },
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        _tap(actor);
                        return null;
                      },
                    ),
                  },
                  child: GestureDetector(
                    key: ValueKey('christmas_actor_${actor.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _tap(actor),
                    onDoubleTap: () => _tap(actor, twice: true),
                    child: SizedBox(
                      width: size,
                      height: size,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _CharacterPainter(
                            image: activityFrame != null
                                ? widget.atlas!.activities
                                : actor.kind == 'santa'
                                ? widget.atlas!.santa
                                : widget.atlas!.friends,
                            frame: activityFrame ?? world.frame(actor),
                            bakedProp: activityFrame != null,
                            actor: actor,
                            motion: motion,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (actor.speech != null && world.time >= actor.speechFrom)
            Positioned(
              left: (center - 112).clamp(6.0, math.max(6.0, width - 230)),
              top: 0,
              width: math.min(width - 12, 224),
              child: _SpeechBubble(
                key: ValueKey('${actor.id}:${actor.speechUntil}'),
                text: actor.speech!,
                speaker: actor.kind == 'santa'
                    ? 'Santa'
                    : actor.kind == 'bunny'
                    ? 'Snowdrop'
                    : actor.id == 'pip'
                    ? 'Pip'
                    : 'Fern',
              ),
            ),
        ],
      ),
    );
  }
}

class _SpeechBubble extends StatefulWidget {
  const _SpeechBubble({super.key, required this.text, required this.speaker});
  final String text, speaker;
  @override
  State<_SpeechBubble> createState() => _SpeechBubbleState();
}

class _SpeechBubbleState extends State<_SpeechBubble> {
  Timer? _expiry;
  bool _show = true;
  @override
  void initState() {
    super.initState();
    // WHY: Even with motion paused/reduced, speech cannot permanently cover UI.
    _expiry = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _show = false);
    });
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      opacity: _show ? 1 : 0,
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(color: const Color(0xFFD3DDE6)),
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x100E263C),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            '${widget.speaker}: ${widget.text}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.2,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    ),
  );
}

class _CharacterPainter extends CustomPainter {
  _CharacterPainter({
    required this.image,
    required this.frame,
    required this.actor,
    required this.motion,
    this.bakedProp = false,
  });
  final ui.Image image;
  final int frame;
  final ChristmasActor actor;
  final bool motion;
  final bool bakedProp;
  @override
  void paint(Canvas canvas, Size size) {
    final cell = image.width / 4;
    // WHY: Each atlas cell is a consistent full-body pose with transparent
    // gutters. Alternate foot poses instead of translating a rigid icon.
    final source = Rect.fromLTWH(
      (frame % 4) * cell,
      (frame ~/ 4) * cell,
      cell,
      image.height / 4,
    );
    final tilt = motion && actor.walking
        ? math.sin(actor.phase * math.pi * 7) * .018
        : 0.0;
    canvas.save();
    canvas.translate(size.width / 2, size.height * .98);
    canvas.rotate(tilt);
    canvas.translate(-size.width / 2, -size.height * .98);
    canvas.drawImageRect(
      image,
      source.deflate(.5),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    if (actor.kind == 'elf' ||
        (actor.kind == 'santa' &&
            !bakedProp &&
            actor.behaviour != ChristmasBehaviour.interrupted)) {
      if (!actor.walking) _prop(canvas, size);
      if (actor.carriedObject != null &&
          (actor.kind == 'santa' ? actor.walking : !actor.walking)) {
        canvas.save();
        canvas.scale(size.width / 100, size.height / 100);
        final drop =
            motion &&
                actor.kind == 'elf' &&
                actor.phase % 16 > 12 &&
                actor.phase % 16 < 14
            ? 18.0
            : 0.0;
        final gift = Rect.fromLTWH(44, 57 + drop, 27, 23);
        canvas.drawRRect(
          RRect.fromRectAndRadius(gift, const Radius.circular(3)),
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xFFE45344), Color(0xFFAB2939)],
            ).createShader(gift),
        );
        canvas.drawRect(
          Rect.fromLTWH(55, 57 + drop, 5, 23),
          Paint()..color = const Color(0xFFF0C14F),
        );
        canvas.drawRect(
          Rect.fromLTWH(44, 63 + drop, 27, 4),
          Paint()..color = const Color(0xFFF0C14F),
        );
        canvas.restore();
      }
    }
  }

  void _prop(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final phase = motion ? math.sin(actor.phase * 2) * 2 : 0.0;
    switch (actor.activity) {
      case ChristmasActivity.list:
        final paper = RRect.fromRectAndRadius(
          Rect.fromLTWH(52, 60 + phase, 23, 25),
          const Radius.circular(3),
        );
        canvas.drawRRect(paper, Paint()..color = const Color(0xFFFFF3CF));
        for (var i = 0; i < 3; i++) {
          canvas.drawLine(
            Offset(56, 67 + phase + i * 5),
            Offset(70, 67 + phase + i * 5),
            Paint()
              ..color = const Color(0xFF937950)
              ..strokeWidth = 1,
          );
        }
      case ChristmasActivity.cocoa:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(56, 65 + phase, 18, 17),
            const Radius.circular(4),
          ),
          Paint()..color = const Color(0xFF6CA4B7),
        );
        canvas.drawCircle(
          Offset(75, 72 + phase),
          5,
          Paint()
            ..color = const Color(0xFF6CA4B7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        if (motion) {
          canvas.drawArc(
            Rect.fromLTWH(60, 55 + phase, 8, 8),
            .3,
            2,
            false,
            Paint()
              ..color = const Color(0xFFB4CFDA)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
        }
      case ChristmasActivity.feed:
        canvas.drawPath(
          Path()
            ..moveTo(63, 69)
            ..lineTo(79, 73)
            ..lineTo(61, 78)
            ..close(),
          Paint()..color = const Color(0xFFE7A04A),
        );
      case ChristmasActivity.decorate:
        canvas.drawCircle(
          Offset(70, 64 + phase),
          5,
          Paint()..color = const Color(0xFFE3B956),
        );
      case ChristmasActivity.rest:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(22, 91, 53, 6),
            const Radius.circular(2),
          ),
          Paint()..color = const Color(0xFF9C785B),
        );
      default:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CharacterPainter old) => true;
}

class _SnowLedgePainter extends CustomPainter {
  const _SnowLedgePainter();
  @override
  void paint(Canvas c, Size s) {
    final path = Path()
      ..moveTo(0, s.height - 12)
      ..cubicTo(
        s.width * .25,
        s.height - 25,
        s.width * .55,
        s.height - 4,
        s.width * .76,
        s.height - 13,
      )
      ..quadraticBezierTo(s.width * .9, s.height - 20, s.width, s.height - 12)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    c.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEDF7FB), Color(0xFFCEE3ED)],
        ).createShader(Offset.zero & s),
    );
    // WHY: A subtle horizon and compact prints anchor the boots to the snow.
    for (var i = 0; i < 5; i++) {
      c.drawOval(
        Rect.fromLTWH(s.width * .36 + i * 9, s.height - 9 + (i % 2) * 3, 4, 2),
        Paint()..color = const Color(0xFFB9D2DF).withValues(alpha: .55),
      );
    }
  }

  @override
  bool shouldRepaint(_SnowLedgePainter old) => false;
}
