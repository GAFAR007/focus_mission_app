/**
 * WHAT: Lightweight alive companion when full 3D is unavailable.
 * WHY: GPU support or motion preferences must never block academic information.
 * HOW: Bounded joint-like vector drawing, natural blink and audio mouth envelope;
 * reduced motion holds a calm pose while retaining the visible companion.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments
import 'dart:math' as math;
import 'package:flutter/material.dart';

class HelperWorld extends StatefulWidget {
  const HelperWorld({super.key, required this.state});
  final Map<String, dynamic> state;
  @override
  State<HelperWorld> createState() => _HelperWorldState();
}

class _HelperWorldState extends State<HelperWorld>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  @override
  void initState() {
    super.initState();
    _updateMotion();
  }

  void _updateMotion() {
    // WHY: Reduced motion and staff's off cap also stop the ticker, not only
    // its visible transforms. Audio mouth poses still redraw from the host.
    if (widget.state['reduced'] == true || widget.state['level'] == 'off') {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant HelperWorld oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Your learning companion',
    image: true,
    child: AnimatedBuilder(
      animation: _clock,
      builder: (_, _) =>
          CustomPaint(painter: _RobotPainter(widget.state, _clock.value)),
    ),
  );
}

class _RobotPainter extends CustomPainter {
  _RobotPainter(this.state, this.time);
  final Map<String, dynamic> state;
  final double time;
  @override
  void paint(Canvas canvas, Size size) {
    final motion = state['reduced'] != true && state['level'] != 'off';
    final t = motion ? time : .5;
    canvas.translate(size.width / 2, size.height * .56);
    final scale = math.min(size.height / 220, size.width / 220);
    canvas.scale(scale);
    final p = Paint();
    void oval(Rect r, Color c) {
      p.color = c;
      canvas.drawOval(r, p);
    }

    void box(Rect r, Color c, double radius) {
      p.color = c;
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)), p);
    }

    oval(const Rect.fromLTWH(-65, 72, 130, 18), const Color(0x25647786));
    box(const Rect.fromLTWH(-33, 58, 26, 24), const Color(0xFF26445C), 12);
    box(const Rect.fromLTWH(7, 58, 26, 24), const Color(0xFF26445C), 12);
    box(const Rect.fromLTWH(-37, -13, 74, 82), const Color(0xFFD7E8ED), 32);
    oval(const Rect.fromLTWH(-22, 5, 44, 38), const Color(0xFF3BB4B5));
    final wave = state['emotion'] == 'wave' ? -24.0 : 13.0;
    box(Rect.fromLTWH(-57, wave, 18, 48), const Color(0xFF9EBBC7), 10);
    box(const Rect.fromLTWH(39, 13, 18, 48), const Color(0xFF9EBBC7), 10);
    box(const Rect.fromLTWH(-52, -82, 104, 73), const Color(0xFFEAF7FC), 28);
    box(const Rect.fromLTWH(-43, -70, 86, 49), const Color(0xFF213E52), 20);
    final blink = t < .025 ? 2.0 : 13.0;
    oval(
      Rect.fromCenter(center: const Offset(-19, -48), width: 14, height: blink),
      const Color(0xFFA1F4F2),
    );
    oval(
      Rect.fromCenter(center: const Offset(19, -48), width: 14, height: blink),
      const Color(0xFFA1F4F2),
    );
    final mouth = (state['mouth'] as num? ?? 0).toDouble();
    box(
      Rect.fromCenter(
        center: const Offset(0, -31),
        width: 22,
        height: 3 + mouth * 10,
      ),
      const Color(0xFFA1F4F2),
      6,
    );
    if (state['theme'] == 'christmas') {
      final path = Path()
        ..moveTo(-42, -81)
        ..quadraticBezierTo(0, -145, 45, -82)
        ..close();
      p.color = const Color(0xFFCA4853);
      canvas.drawPath(path, p);
      box(const Rect.fromLTWH(-47, -88, 94, 13), Colors.white, 8);
    }
  }

  @override
  bool shouldRepaint(covariant _RobotPainter old) =>
      old.time != time || old.state != state;
}
