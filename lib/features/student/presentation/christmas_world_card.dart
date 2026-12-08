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
    this.onObjectTap,
  });
  final ChristmasWorldController world;
  final int seed;
  final String label;
  final ChristmasWorldAtlas? atlas;
  final ValueChanged<String> onSpeech;
  final void Function(String id, String kind)? onObjectTap;
  @override
  State<ChristmasWorldCard> createState() => _ChristmasWorldCardState();
}

class _ChristmasWorldCardState extends State<ChristmasWorldCard> {
  ScrollPosition? _scroll;
  bool _visible = false, _scheduled = false;
  final _objectTaps = <String, int>{};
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
      widget.world.register(
        widget.seed,
        widget.label,
        visible,
        width: box.size.width,
      );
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
          ? world.inCard(widget.seed).toList()
          : <ChristmasActor>[];
      // WHY: Only the reserved ledge accepts character input. The rest of the
      // card keeps its original hit testing and single primary learning action.
      return ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final ground = constraints.maxHeight - 13;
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
                  if (widget.atlas != null)
                    _actor(context, actor, width, ground),
                for (final object in world.objects.values)
                  if (object.carriers.isEmpty && object.location == widget.seed)
                    _object(object, width, ground),
                for (final object in world.objects.values)
                  if (object.carriers.isNotEmpty &&
                      world.actors
                              .firstWhere((a) => a.id == object.carriers.first)
                              .location ==
                          widget.seed)
                    _object(object, width, ground),
              ],
            );
          },
        ),
      );
    },
  );
  Widget _actor(
    BuildContext context,
    ChristmasActor actor,
    double width,
    double ground,
  ) {
    final world = widget.world;
    final size = actor.kind == 'santa'
        ? 100.0
        : actor.kind == 'elf'
        ? 58.0
        : 42.0;
    final center = actor.x * width;
    final activityFrame = world.activityFrame(actor);
    final motion = !world.paused && !world.reducedMotion;
    final step = actor.phase * math.pi * 7;
    final hop = motion && actor.kind == 'bunny' && actor.walking
        ? math.max(0.0, math.sin(step)) * 10
        : 0.0;
    // WHY: Feet stay on one shared ground plane. Only a hopping bunny leaves it;
    // its shadow remains on the snow and tightens on landing.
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
                      : '${actor.id == 'pip' ? 'Jingles' : 'Holly'}, the ${actor.personality} elf'}, ${world.activityLabel(actor)}. Greet character.',
              child: Tooltip(
                message: actor.kind == 'santa'
                    ? 'Say hello to Santa'
                    : actor.kind == 'bunny'
                    ? 'Say hello to Snowdrop'
                    : 'Say hello to ${actor.id == 'pip' ? 'Jingles' : 'Holly'}',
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
                            bending: world.deliveries.any(
                              (job) =>
                                  job.helpers.contains(actor) &&
                                  (job.stage == 'lift' || job.stage == 'lower'),
                            ),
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
                duration: Duration(
                  milliseconds:
                      ((actor.speechUntil - world.time).clamp(1, 15) * 1000)
                          .round(),
                ),
                speaker: actor.kind == 'santa'
                    ? 'Santa'
                    : actor.kind == 'bunny'
                    ? 'Snowdrop'
                    : actor.id == 'pip'
                    ? 'Jingles'
                    : 'Holly',
              ),
            ),
        ],
      ),
    );
  }

  Widget _object(ChristmasObject object, double width, double ground) {
    final world = widget.world;
    final carriers = world.actors
        .where((a) => object.carriers.contains(a.id))
        .toList();
    final x = carriers.isEmpty
        ? object.x
        : carriers.fold<double>(0, (sum, a) => sum + a.x) / carriers.length;
    final size = object.large ? 44.0 : 28.0;
    final carrierSize = carriers.any((a) => a.kind == 'santa') ? 100.0 : 58.0;
    final lift = carriers.isEmpty ? 0.0 : carrierSize * .28;
    final taps = _objectTaps[object.id] ?? 0;
    return Positioned(
      key: ValueKey('world_object_${object.id}'),
      left: x * width - 24,
      top: ground - 35 - lift,
      width: 48,
      height: 48,
      child: Semantics(
        button: carriers.isEmpty,
        label:
            '${object.large ? 'Large ' : ''}Christmas ${object.kind}${carriers.isNotEmpty ? ', being carried' : ''}',
        child: TweenAnimationBuilder<double>(
          key: ValueKey('${object.id}_$taps'),
          tween: Tween(
            begin:
                taps == 0 || widget.world.paused || widget.world.reducedMotion
                ? 0
                : 1,
            end: 0,
          ),
          duration: const Duration(milliseconds: 650),
          builder: (context, reaction, child) => Transform.rotate(
            angle: math.sin(reaction * math.pi * 6) * .18,
            child: Transform.scale(
              scale: 1 + math.sin(reaction * math.pi) * .18,
              child: child,
            ),
          ),
          child: IconButton(
            tooltip: object.kind == 'bell'
                ? (widget.seed.isOdd
                      ? 'Play Christmas tune'
                      : 'Ring Christmas bell')
                : object.kind == 'tree'
                ? 'Make Christmas tree sparkle'
                : 'Open Christmas gift',
            onPressed: carriers.isNotEmpty
                ? null
                : () {
                    setState(() => _objectTaps[object.id] = taps + 1);
                    widget.onObjectTap?.call(object.id, object.kind);
                  },
            padding: EdgeInsets.zero,
            icon: object.kind == 'bell'
                ? Icon(
                    Icons.notifications_active_rounded,
                    size: size,
                    color: const Color(0xFF9F6B09),
                  )
                : CustomPaint(
                    size: Size(size, size),
                    painter: _WorldObjectPainter(object, taps),
                  ),
          ),
        ),
      ),
    );
  }
}

class _SpeechBubble extends StatefulWidget {
  const _SpeechBubble({
    super.key,
    required this.text,
    required this.speaker,
    required this.duration,
  });
  final String text, speaker;
  final Duration duration;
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
    _expiry = Timer(widget.duration, () {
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
    this.bending = false,
  });
  final ui.Image image;
  final int frame;
  final ChristmasActor actor;
  final bool motion;
  final bool bakedProp, bending;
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
    canvas.rotate(
      tilt + (bending && motion ? math.sin(actor.phase * 2).abs() * .15 : 0),
    );
    if (actor.facingLeft) {
      canvas.scale(-1, 1);
    }
    canvas.translate(-size.width / 2, -size.height * .98);
    canvas.drawImageRect(
      image,
      source.deflate(.5),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    if (actor.id == 'fern') {
      // WHY: Holly keeps a visible identity even though the shared atlas is reused.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * .40,
            size.height * .49,
            size.width * .23,
            size.height * .045,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xFFBA3D55),
      );
    }
    if (actor.speaking && actor.mouth > .12) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(
            size.width * .50,
            size.height * (actor.kind == 'bunny' ? .57 : .40),
          ),
          width: size.width * .055,
          height: size.height * .045 * actor.mouth,
        ),
        Paint()..color = const Color(0xFF714539),
      );
    }
    if (actor.kind == 'elf' ||
        (actor.kind == 'santa' &&
            !bakedProp &&
            actor.behaviour != ChristmasBehaviour.interrupted)) {
      if (!actor.walking) _prop(canvas, size);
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

class _WorldObjectPainter extends CustomPainter {
  _WorldObjectPainter(this.object, this.taps);
  final ChristmasObject object;
  final int taps;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawOval(
      Rect.fromLTWH(w * .12, h * .90, w * .76, h * .09),
      Paint()..color = const Color(0x2255748C),
    );
    if (object.kind == 'tree') {
      canvas.drawRect(
        Rect.fromLTWH(w * .44, h * .70, w * .12, h * .25),
        Paint()..color = const Color(0xFF9D7044),
      );
      for (var i = 0; i < 3; i++) {
        final top = h * (.08 + i * .20);
        canvas.drawPath(
          Path()
            ..moveTo(w * .5, top)
            ..lineTo(w * (.20 - i * .07), top + h * .44)
            ..lineTo(w * (.80 + i * .07), top + h * .44)
            ..close(),
          Paint()
            ..shader = const LinearGradient(
              colors: [Color(0xFF65AC83), Color(0xFF237454)],
            ).createShader(Offset.zero & size),
        );
      }
      for (var i = 0; i < 5; i++) {
        canvas.drawCircle(
          Offset(w * (.3 + (i % 3) * .2), h * (.4 + i * .10)),
          w * .04,
          Paint()
            ..color = taps.isEven
                ? const Color(0xFFFFD66B)
                : const Color(0xFFE7867C),
        );
      }
      canvas.drawCircle(
        Offset(w * .5, h * .07),
        w * .07,
        Paint()..color = const Color(0xFFFFD66B),
      );
    } else {
      const colours = [
        Color(0xFFC34C58),
        Color(0xFF4C91A6),
        Color(0xFF8075B6),
        Color(0xFFCB8B43),
      ];
      final colour =
          colours[object.id.codeUnits.fold<int>(0, (a, b) => a + b) %
              colours.length];
      final box = Rect.fromLTWH(w * .10, h * .25, w * .80, h * .65);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(4)),
        Paint()
          ..shader = LinearGradient(
            colors: [colour, colour.withValues(alpha: .75)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(box),
      );
      canvas.drawRect(
        Rect.fromLTWH(w * .44, h * .25, w * .14, h * .65),
        Paint()..color = const Color(0xFFFFD66B),
      );
      canvas.drawRect(
        Rect.fromLTWH(w * .10, h * .43, w * .80, h * .12),
        Paint()..color = const Color(0xFFFFD66B),
      );
      for (final side in [-1.0, 1.0]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * .5 + side * w * .13, h * .20),
            width: w * .28,
            height: h * .20,
          ),
          Paint()
            ..color = const Color(0xFFFFD66B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WorldObjectPainter old) =>
      old.taps != taps || old.object.id != object.id;
}
