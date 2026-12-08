/**
 * WHAT: Scattered December ornaments, gentle snow and a snow-clearing Santa.
 * WHY: Seasonal surprises belong throughout student cards without covering work.
 * HOW: Keep presentation local, reserve clear ornament space, play audio on taps,
 * and respect pause and system reduced motion. No progress or API side effects.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../shared/widgets/soft_panel.dart';
import 'christmas_bell_stub.dart'
    if (dart.library.html) 'christmas_bell_web.dart'
    as bell;

typedef ChristmasHomeBuilder =
    Widget Function(BuildContext context, Widget ornaments, Widget santa);

class StudentChristmasDecorations extends StatefulWidget {
  const StudentChristmasDecorations({
    super.key,
    required this.builder,
    this.date,
    this.onBellTap,
    this.onTuneTap,
    this.ambient = true,
  });
  final ChristmasHomeBuilder builder;
  final DateTime? date;
  final VoidCallback? onBellTap;
  final VoidCallback? onTuneTap;
  final bool ambient;
  @override
  State<StudentChristmasDecorations> createState() =>
      _StudentChristmasDecorationsState();
}

class _StudentChristmasDecorationsState
    extends State<StudentChristmasDecorations>
    with SingleTickerProviderStateMixin {
  late final _snow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  final _bell = bell.ChristmasBell();
  bool _paused = false;
  int _giftCount = 0;
  String _message = 'Little surprises are tucked around your cards.';
  bool get _december => (widget.date ?? DateTime.now()).month == 12;
  bool get _reducedMotion =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(covariant StudentChristmasDecorations oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
  }

  void _updateMotion() {
    // WHY: Optional decoration must respect both local pause and accessibility.
    final visible = TickerMode.of(context);
    // WHY: A tune must stop when another route covers its student page.
    if (!visible) _bell.stop();
    if (_december && widget.ambient && visible && !_paused && !_reducedMotion) {
      if (!_snow.isAnimating) _snow.repeat();
    } else {
      _snow.stop();
    }
  }

  @override
  void dispose() {
    _snow.dispose();
    _bell.dispose();
    super.dispose();
  }

  void _notice(String message) {
    if (!mounted) return;
    setState(() => _message = message);
    // WHY: Gifts deep down a page should be readable without scrolling to the top.
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }

  void _play(bool melody) {
    final callback = melody ? widget.onTuneTap : widget.onBellTap;
    if (callback != null) {
      callback();
      return;
    }
    // WHY: Start directly inside the tap gesture; no delayed preload/await first.
    unawaited(
      _bell.ring(melody: melody).then((played) {
        if (!played) {
          _notice(
            'Sound could not play. Check your volume and tap the bell again.',
          );
        }
      }),
    );
  }

  void _gift() {
    const messages = [
      'You bring something special to this world.',
      'Small steps still take you somewhere wonderful.',
      'Your ideas matter. Keep being curious!',
      'You can be proud of the effort you make.',
      'There is only one you, and that is a lovely thing.',
      'A fresh start can begin with one small step.',
    ];
    _notice(messages[_giftCount++ % messages.length]);
  }

  Widget _header() => Container(
    key: const Key('christmas_ornaments'),
    margin: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        const ExcludeSemantics(
          child: CustomPaint(
            size: Size(42, 58),
            painter: _ChristmasTreePainter(),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Christmas surprises',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              Semantics(
                liveRegion: true,
                child: Text(_message, style: const TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: _reducedMotion
              ? 'Reduced motion is on'
              : _paused
              ? 'Play Christmas decorations'
              : 'Pause Christmas decorations',
          onPressed: _reducedMotion
              ? null
              : () {
                  setState(() => _paused = !_paused);
                  _updateMotion();
                  if (_paused) _bell.stop();
                },
          icon: Icon(
            _paused || _reducedMotion
                ? Icons.play_circle_outline_rounded
                : Icons.pause_circle_outline_rounded,
          ),
        ),
        IconButton(
          tooltip: 'Stop Christmas sound',
          onPressed: _bell.stop,
          icon: const Icon(Icons.volume_off_rounded),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    // WHY: Seasonal presentation disappears after December; saved work is untouched.
    if (!_december) {
      return widget.builder(
        context,
        const SizedBox.shrink(),
        const SizedBox.shrink(),
      );
    }
    return _ChristmasScope(
      motion: !_paused && !_reducedMotion,
      snow: _snow,
      onPlay: _play,
      onGift: _gift,
      child: Builder(
        builder: (context) => Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _SnowPainter(_snow)),
                  ),
                ),
              ),
            ),
            widget.builder(
              context,
              _header(),
              Semantics(
                label: 'Santa gently clearing snow',
                image: true,
                child: SizedBox(
                  height: 126,
                  width: double.infinity,
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _SantaSnowPainter(_snow)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChristmasScope extends InheritedWidget {
  const _ChristmasScope({
    required super.child,
    required this.motion,
    required this.snow,
    required this.onPlay,
    required this.onGift,
  });
  final bool motion;
  final Animation<double> snow;
  final ValueChanged<bool> onPlay;
  final VoidCallback onGift;
  @override
  bool updateShouldNotify(_ChristmasScope oldWidget) =>
      motion != oldWidget.motion;
}

/// Keeps surprises and snow inside the existing card, with no outer frame.
class ChristmasScatter extends StatelessWidget {
  const ChristmasScatter({
    super.key,
    required this.child,
    required this.seed,
    this.count = 3,
    this.compact = false,
  });
  final Widget child;
  final int seed;
  final int count;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ChristmasScope>();
    if (scope == null) return child;
    if (compact) return _inside(scope, child);
    // WHY: The descendant panel owns its fill and width. Decorating its content
    // avoids a second frame or alternating left/right gutters around the card.
    return SoftPanelContentDecoration(
      builder: (content) => _inside(scope, content),
      child: child,
    );
  }

  Widget _inside(_ChristmasScope scope, Widget content) {
    final variant = seed.abs() % 3;
    Widget ornament(int index) => _ChristmasOrnament(
      key: ValueKey('christmas_${seed}_$index'),
      kind: index,
      melody: seed.isOdd,
      rotation: (seed % 5 - 2) * .07,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        key: ValueKey('christmas_scatter_$seed'),
        children: [
          Positioned.fill(
            child: IgnorePointer(
              key: ValueKey('christmas_card_snow_$seed'),
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SnowPainter(scope.snow, inside: true),
                  ),
                ),
              ),
            ),
          ),
          // WHY: Equal horizontal insets keep content aligned for every seed.
          // Short interior bands keep ornaments off reading and action areas.
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(0, 58, 0, 0)
                : const EdgeInsets.only(top: 58, bottom: 48),
            child: SizedBox(width: double.infinity, child: content),
          ),
          Positioned(
            top: variant == 2 ? 0 : 4,
            left: variant == 1 ? null : 12,
            right: variant == 1 ? 16 : null,
            child: ornament(0),
          ),
          Positioned(
            top: variant == 2 ? 10 : 0,
            left: variant == 1 ? 24 : null,
            right: variant == 1 ? null : 24,
            child: ornament(1),
          ),
          if (!compact && count >= 3)
            Positioned(
              bottom: 0,
              left: variant == 1 ? null : 38 + variant * 16,
              right: variant == 1 ? 40 : null,
              child: ornament(2),
            ),
        ],
      ),
    );
  }
}

class _ChristmasOrnament extends StatefulWidget {
  const _ChristmasOrnament({
    super.key,
    required this.kind,
    required this.melody,
    required this.rotation,
  });
  final int kind;
  final bool melody;
  final double rotation;
  @override
  State<_ChristmasOrnament> createState() => _ChristmasOrnamentState();
}

class _ChristmasOrnamentState extends State<_ChristmasOrnament>
    with SingleTickerProviderStateMixin {
  late final _reaction = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  bool _sparkled = false;
  _ChristmasScope get _scope =>
      context.dependOnInheritedWidgetOfExactType<_ChristmasScope>()!;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // WHY: Pause stops an in-flight reaction too, rather than just ambient snow.
    if (!_scope.motion) _reaction.stop();
  }

  @override
  void dispose() {
    _reaction.dispose();
    super.dispose();
  }

  void _tap() {
    final scope = _scope;
    if (scope.motion) {
      _reaction.forward(from: 0);
    } else {
      setState(() => _sparkled = !_sparkled);
    }
    if (widget.kind == 0) scope.onPlay(widget.melody);
    if (widget.kind == 2) scope.onGift();
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    final label = widget.kind == 0
        ? widget.melody
              ? 'Play Christmas tune'
              : 'Ring Christmas bell'
        : widget.kind == 1
        ? 'Make Christmas tree sparkle'
        : 'Open Christmas gift';
    final color = widget.kind == 0
        ? const Color(0xFF986309)
        : widget.kind == 1
        ? const Color(0xFF23705A)
        : const Color(0xFFB2434F);
    return SizedBox(
      width: 48,
      height: 48,
      child: AnimatedBuilder(
        animation: _reaction,
        builder: (context, _) {
          final t = _reaction.value;
          final burst = widget.kind == 1 && scope.motion && t > 0 && t < 1;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (burst)
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      size: const Size(48, 48),
                      painter: _OrnamentBurstPainter(t),
                    ),
                  ),
                ),
              Transform.rotate(
                angle:
                    widget.rotation +
                    (scope.motion
                        ? math.sin(t * math.pi * 6) * (1 - t) * .25
                        : 0),
                // WHY: The reaction never shrinks the 48-pixel tap target.
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    tooltip: label,
                    onPressed: _tap,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: widget.kind == 1
                        ? Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              const CustomPaint(
                                size: Size(28, 38),
                                painter: _ChristmasTreePainter(),
                              ),
                              if (_sparkled && !scope.motion)
                                const Positioned(
                                  top: -4,
                                  right: -8,
                                  child: Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 18,
                                    color: Color(0xFFB17A15),
                                  ),
                                ),
                            ],
                          )
                        : Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                widget.kind == 0
                                    ? Icons.notifications_active_rounded
                                    : Icons.redeem_rounded,
                                color: color,
                                size: 29,
                              ),
                              if (widget.kind == 0 && widget.melody)
                                const Positioned(
                                  right: -6,
                                  bottom: -3,
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    size: 15,
                                    color: Color(0xFF986309),
                                  ),
                                ),
                            ],
                          ),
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

class _OrnamentBurstPainter extends CustomPainter {
  const _OrnamentBurstPainter(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFDBAE42).withValues(alpha: 1 - progress);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final c = Offset(
        24 + math.cos(a) * (8 + 22 * progress),
        24 + math.sin(a) * (8 + 22 * progress),
      );
      canvas.drawCircle(c, 2.5 * (1 - progress) + .8, paint);
      canvas.drawLine(
        c - const Offset(4, 0),
        c + const Offset(4, 0),
        paint..strokeWidth = 1.5,
      );
      canvas.drawLine(c - const Offset(0, 4), c + const Offset(0, 4), paint);
    }
  }

  @override
  bool shouldRepaint(_OrnamentBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.motion, {this.inside = false}) : super(repaint: motion);
  final Animation<double> motion;
  final bool inside;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFCEE6F6).withValues(alpha: .6);
    // WHY: Sparse, slow interior flakes sit above the fill but behind content.
    // The enclosing IgnorePointer preserves every reading and action target.
    for (var i = 0; i < (inside ? 14 : 24); i++) {
      final x =
          ((i * .6180339 + math.sin(motion.value * math.pi * 2 + i) * .015) %
              1) *
          size.width;
      final y = ((i * .173 + motion.value) % 1) * size.height;
      final radius = inside ? 1.3 + i % 2 : 1.5 + i % 3;
      canvas.drawCircle(Offset(x, y), radius, paint);
      if (i % 5 == 0) {
        final stroke = Paint()
          ..color = const Color(0xFFB8D5EA)
          ..strokeWidth = 1;
        canvas.drawLine(Offset(x - 5, y), Offset(x + 5, y), stroke);
        canvas.drawLine(Offset(x, y - 5), Offset(x, y + 5), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.motion != motion || oldDelegate.inside != inside;
}

class _ChristmasTreePainter extends CustomPainter {
  const _ChristmasTreePainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 66, size.height / 88);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(29, 64, 8, 17),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF906744),
    );
    for (final tier in [
      const Rect.fromLTWH(7, 39, 52, 34),
      const Rect.fromLTWH(13, 25, 40, 32),
      const Rect.fromLTWH(20, 12, 26, 29),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(tier.center.dx, tier.top)
          ..lineTo(tier.right, tier.bottom)
          ..quadraticBezierTo(
            tier.center.dx,
            tier.bottom + 5,
            tier.left,
            tier.bottom,
          )
          ..close(),
        Paint()..color = const Color(0xFF2E7D67),
      );
    }
    final garland = Paint()
      ..color = const Color(0xFFF0D28A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(
      Path()
        ..moveTo(22, 29)
        ..quadraticBezierTo(33, 38, 44, 35)
        ..moveTo(17, 46)
        ..quadraticBezierTo(33, 55, 51, 52)
        ..moveTo(11, 63)
        ..quadraticBezierTo(33, 73, 56, 68),
      garland,
    );
    for (var i = 0; i < 7; i++) {
      const points = [
        Offset(29, 28),
        Offset(39, 39),
        Offset(23, 46),
        Offset(44, 52),
        Offset(20, 64),
        Offset(36, 65),
        Offset(49, 67),
      ];
      canvas.drawCircle(
        points[i],
        2.5,
        Paint()
          ..color = i.isEven
              ? const Color(0xFFE9B951)
              : const Color(0xFFC46C70),
      );
    }
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final r = i.isEven ? 8.0 : 3.8;
      final x = 33 + math.cos(angle) * r, y = 11 + math.sin(angle) * r;
      if (i == 0) {
        star.moveTo(x, y);
      } else {
        star.lineTo(x, y);
      }
    }
    canvas.drawPath(star..close(), Paint()..color = const Color(0xFFE3B34B));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChristmasTreePainter oldDelegate) => false;
}

class _SantaSnowPainter extends CustomPainter {
  _SantaSnowPainter(this.motion) : super(repaint: motion);
  final Animation<double> motion;
  @override
  void paint(Canvas canvas, Size size) {
    final t = motion.value;
    final forward = t < .5;
    final travel = forward ? t * 2 : (1 - t) * 2;
    final x = 12 + math.max(0, size.width - 112) * travel;
    final snow = Paint()..color = const Color(0xFFF9FDFF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 111, size.width, 12),
        const Radius.circular(6),
      ),
      snow,
    );
    // WHY: A low cleared path trails the shovel; the deeper snow stays ahead.
    final bank = forward
        ? Rect.fromLTRB(x + 88, 101, size.width, 122)
        : Rect.fromLTRB(0, 101, x + 12, 122);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bank, const Radius.circular(10)),
      snow,
    );
    canvas.save();
    canvas.translate(forward ? x : x + 100, 9);
    if (!forward) canvas.scale(-1, 1);
    canvas.translate(0, math.sin(t * math.pi * 20) * 1.3);
    final red = Paint()..color = const Color(0xFFBD505A);
    final ink = Paint()..color = const Color(0xFF36506B);
    final white = Paint()..color = const Color(0xFFFFFFFF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 77, 15, 18),
        const Radius.circular(5),
      ),
      ink,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(41, 77, 15, 18),
        const Radius.circular(5),
      ),
      ink,
    );
    canvas.drawOval(const Rect.fromLTWH(13, 37, 48, 49), red);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(16, 69, 43, 8),
        const Radius.circular(3),
      ),
      ink,
    );
    canvas.drawRect(
      const Rect.fromLTWH(32, 69, 11, 8),
      Paint()..color = const Color(0xFFECCB7D),
    );
    canvas.drawCircle(
      const Offset(36, 29),
      17,
      Paint()..color = const Color(0xFFF1C3A4),
    );
    canvas.drawOval(const Rect.fromLTWH(18, 31, 36, 27), white);
    canvas.drawCircle(
      const Offset(36, 30),
      4,
      Paint()..color = const Color(0xFFD5917D),
    );
    canvas.drawCircle(const Offset(30, 24), 1.4, ink);
    canvas.drawCircle(const Offset(42, 24), 1.4, ink);
    canvas.drawPath(
      Path()
        ..moveTo(19, 16)
        ..quadraticBezierTo(30, -5, 51, 9)
        ..lineTo(56, 22)
        ..quadraticBezierTo(42, 10, 19, 19)
        ..close(),
      red,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 13, 37, 7),
        const Radius.circular(4),
      ),
      white,
    );
    canvas.drawCircle(const Offset(57, 23), 5, white);
    canvas.drawLine(
      const Offset(52, 53),
      const Offset(70, 65),
      Paint()
        ..color = red.color
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(const Offset(71, 65), 5, white);
    canvas.drawLine(
      const Offset(69, 58),
      const Offset(87, 90),
      Paint()
        ..color = const Color(0xFF88775E)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(78, 83, 20, 12),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF7CACC2),
    );
    canvas.drawCircle(const Offset(97, 90), 4, snow);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SantaSnowPainter oldDelegate) =>
      oldDelegate.motion != motion;
}
