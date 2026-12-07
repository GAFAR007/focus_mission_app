/**
 * WHAT: December-only ornaments, gentle snow and a snow-clearing Santa for home.
 * WHY: A little seasonal delight should stay optional and outside learning cards.
 * HOW: Paint original vector art behind content, keep ornament state local,
 * play bells only on taps, and respect pause and system reduced-motion settings.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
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
  });
  final ChristmasHomeBuilder builder;
  final DateTime? date;
  final VoidCallback? onBellTap;
  @override
  State<StudentChristmasDecorations> createState() =>
      _StudentChristmasDecorationsState();
}

class _StudentChristmasDecorationsState
    extends State<StudentChristmasDecorations>
    with TickerProviderStateMixin {
  late final _snow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  late final _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  final _bell = bell.ChristmasBell();
  final _hiddenTrees = <int>{};
  bool _paused = false;
  int _giftCount = 0;
  String _message = 'A little Christmas cheer, one small win at a time.';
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
    // WHY: Motion is decoration only; system accessibility and local pause win.
    if (_december && !_paused && !_reducedMotion) {
      if (!_snow.isAnimating) _snow.repeat();
    } else {
      _snow.stop();
      _ring.stop();
    }
  }

  @override
  void dispose() {
    _snow.dispose();
    _ring.dispose();
    _bell.dispose();
    super.dispose();
  }

  void _ringBell() {
    if (!_paused && !_reducedMotion) _ring.forward(from: 0);
    if (widget.onBellTap != null) {
      widget.onBellTap!();
    } else {
      unawaited(_bell.ring());
    }
  }

  void _openGift(int index) {
    // WHY: Gifts provide encouragement only, with no XP or progress side effects.
    const messages = [
      'You bring something special to this world.',
      'Small steps still take you somewhere wonderful.',
      'Your ideas matter. Keep being curious!',
      'You can be proud of the effort you make.',
      'There is only one you, and that is a lovely thing.',
      'A fresh start can begin with one small step.',
    ];
    setState(
      () => _message = messages[(index + _giftCount++) % messages.length],
    );
  }

  Widget _ornament(
    String label,
    Widget icon,
    VoidCallback action, {
    Key? key,
  }) => IconButton(
    key: key,
    tooltip: label,
    onPressed: action,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: icon,
    iconSize: 30,
  );

  Widget _littleOrnaments() => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (var i = 0; i < 3; i++)
        SizedBox(
          width: 48,
          height: 48,
          child: AnimatedSwitcher(
            duration: _reducedMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: _hiddenTrees.contains(i)
                ? const SizedBox.shrink()
                : _ornament(
                    'Hide little Christmas tree ${i + 1}',
                    const Icon(Icons.park_rounded, color: Color(0xFF2B7964)),
                    () => setState(() => _hiddenTrees.add(i)),
                    key: ValueKey('christmas_tree_$i'),
                  ),
          ),
        ),
      for (var i = 0; i < 2; i++)
        _ornament(
          'Open Christmas gift ${i + 1}',
          Icon(
            Icons.redeem_rounded,
            color: i == 0 ? const Color(0xFFBA4F56) : const Color(0xFF2B7964),
          ),
          () => _openGift(i),
        ),
    ],
  );

  Widget _header() => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 760;
      return Container(
        key: const Key('christmas_ornaments'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFBEDDD4)),
          gradient: const LinearGradient(
            colors: [Color(0xFFF1FAF5), Color(0xFFFFF9E9)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const ExcludeSemantics(
                  child: CustomPaint(
                    size: Size(66, 88),
                    painter: _ChristmasTreePainter(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'A season of small wins',
                        style: TextStyle(
                          color: Color(0xFF205A4D),
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Tap a bell, tree or gift.',
                        style: TextStyle(color: Color(0xFF47615E)),
                      ),
                      Wrap(
                        children: [
                          for (var i = 0; i < 2; i++)
                            _ornament(
                              'Ring Christmas bell ${i + 1}',
                              AnimatedBuilder(
                                animation: _ring,
                                builder: (_, child) => Transform.rotate(
                                  angle:
                                      math.sin(_ring.value * math.pi * 8) *
                                      (1 - _ring.value) *
                                      .22,
                                  child: child,
                                ),
                                child: const Icon(
                                  Icons.notifications_active_rounded,
                                  color: Color(0xFFB17A15),
                                ),
                              ),
                              _ringBell,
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
                                  },
                            icon: Icon(
                              _paused || _reducedMotion
                                  ? Icons.play_circle_outline_rounded
                                  : Icons.pause_circle_outline_rounded,
                              color: const Color(0xFF47615E),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (wide) _littleOrnaments(),
              ],
            ),
            if (!wide) _littleOrnaments(),
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: Text(
                  _message,
                  style: const TextStyle(
                    color: Color(0xFF47615E),
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    // WHY: Seasonal presentation disappears after December; app data is untouched.
    if (!_december) {
      return widget.builder(
        context,
        const SizedBox.shrink(),
        const SizedBox.shrink(),
      );
    }
    return Stack(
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
    );
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.motion) : super(repaint: motion);
  final Animation<double> motion;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFCEE6F6).withValues(alpha: .6);
    // WHY: Sparse, slow flakes stay behind opaque cards and never catch taps.
    for (var i = 0; i < 24; i++) {
      final x =
          ((i * .6180339 + math.sin(motion.value * math.pi * 2 + i) * .015) %
              1) *
          size.width;
      final y = ((i * .173 + motion.value) % 1) * size.height;
      final radius = 1.5 + i % 3;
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
      oldDelegate.motion != motion;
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
