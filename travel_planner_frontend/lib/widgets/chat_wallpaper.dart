import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/app_theme.dart';

/// The chat's background (DECISIONS 080): the cream message area with a
/// repeating tile of travel line drawings in sand, like a chat app's
/// wallpaper. Drawn in code, so it needs no image file or package. Purely
/// decorative: excluded from semantics.
class ChatWallpaper extends StatelessWidget {
  final Widget child;
  const ChatWallpaper({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        const ExcludeSemantics(
            child: RepaintBoundary(
                child: CustomPaint(painter: TravelWallpaperPainter()))),
        child,
      ]);
}

/// One 240-unit tile of twelve travel drawings, each on a 24-unit grid,
/// repeated across the area at [tileSize] pixels.
class TravelWallpaperPainter extends CustomPainter {
  final Color background, stroke;
  final double tileSize;
  const TravelWallpaperPainter(
      {this.background = AppTheme.chatWallpaper,
      this.stroke = AppTheme.chatDoodle,
      this.tileSize = 220});

  // (drawing, x, y, rotation in degrees) inside the 240-unit tile.
  static final List<(void Function(Canvas, Paint), double, double, double)>
      _placed = [
    (_suitcase, 14, 12, -12),
    (_plane, 92, 26, 16),
    (_pin, 178, 10, 0),
    (_camera, 46, 76, -8),
    (_compass, 136, 82, 0),
    (_palm, 204, 70, 10),
    (_ticket, 8, 138, -15),
    (_balloon, 86, 140, 0),
    (_sun, 166, 146, 8),
    (_passport, 40, 200, 6),
    (_mountain, 124, 204, 0),
    (_backpack, 200, 200, -10),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final scale = tileSize / 240;
    final paint = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var ty = 0.0; ty < size.height; ty += tileSize) {
      for (var tx = 0.0; tx < size.width; tx += tileSize) {
        canvas.save();
        canvas.translate(tx, ty);
        canvas.scale(scale);
        for (final (draw, x, y, degrees) in _placed) {
          canvas.save();
          canvas.translate(x + 12, y + 12);
          canvas.rotate(degrees * math.pi / 180);
          canvas.translate(-12, -12);
          draw(canvas, paint);
          canvas.restore();
        }
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(TravelWallpaperPainter old) =>
      old.background != background ||
      old.stroke != stroke ||
      old.tileSize != tileSize;

  static void _lines(Canvas c, Paint p, List<List<double>> polylines) {
    for (final pts in polylines) {
      final path = Path()..moveTo(pts[0], pts[1]);
      for (var i = 2; i + 1 < pts.length; i += 2) {
        path.lineTo(pts[i], pts[i + 1]);
      }
      c.drawPath(path, p);
    }
  }

  static void _box(Canvas c, Paint p, double x, double y, double w, double h) =>
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), const Radius.circular(2)),
          p);

  static void _suitcase(Canvas c, Paint p) {
    _box(c, p, 5, 7, 14, 13);
    _lines(c, p, [
      [9, 7, 9, 4, 15, 4, 15, 7],
      [9, 11, 9, 16],
      [15, 11, 15, 16],
    ]);
  }

  static void _plane(Canvas c, Paint p) {
    c.drawPath(
        Path()
          ..moveTo(3, 12)
          ..lineTo(21, 4)
          ..lineTo(14, 22)
          ..lineTo(11, 15)
          ..close(),
        p);
    _lines(c, p, [
      [11, 15, 21, 4]
    ]);
  }

  static void _pin(Canvas c, Paint p) {
    c.drawPath(
        Path()
          ..moveTo(12, 21)
          ..cubicTo(12, 21, 6, 15, 6, 10)
          ..arcToPoint(const Offset(18, 10), radius: const Radius.circular(6))
          ..cubicTo(18, 15, 12, 21, 12, 21),
        p);
    c.drawCircle(const Offset(12, 10), 2, p);
  }

  static void _camera(Canvas c, Paint p) {
    _box(c, p, 3, 7, 18, 13);
    _lines(c, p, [
      [8, 7, 10, 4, 14, 4, 16, 7]
    ]);
    c.drawCircle(const Offset(12, 13), 4, p);
  }

  static void _compass(Canvas c, Paint p) {
    c.drawCircle(const Offset(12, 12), 9, p);
    c.drawPath(
        Path()
          ..moveTo(15, 9)
          ..lineTo(13, 14)
          ..lineTo(9, 15)
          ..lineTo(11, 10)
          ..close(),
        p);
  }

  static void _palm(Canvas c, Paint p) {
    _lines(c, p, [
      [12, 21, 12, 10]
    ]);
    for (final (a, b, d, e, f, g) in const [
      (10.0, 6.0, 6.0, 6.0, 4.0, 8.0),
      (14.0, 6.0, 18.0, 6.0, 20.0, 8.0),
      (11.0, 7.0, 8.0, 5.0, 6.0, 5.0),
      (13.0, 7.0, 16.0, 5.0, 18.0, 5.0),
    ]) {
      c.drawPath(
          Path()
            ..moveTo(12, 10)
            ..cubicTo(a, b, d, e, f, g),
          p);
    }
  }

  static void _ticket(Canvas c, Paint p) {
    _box(c, p, 3, 6, 18, 12);
    _lines(c, p, [
      [14, 7, 14, 9],
      [14, 11, 14, 13],
      [14, 15, 14, 17],
    ]);
  }

  static void _balloon(Canvas c, Paint p) {
    c.drawPath(
        Path()
          ..moveTo(12, 3)
          ..arcToPoint(const Offset(18, 9), radius: const Radius.circular(6))
          ..cubicTo(18, 13, 14, 16, 12, 17)
          ..cubicTo(10, 16, 6, 13, 6, 9)
          ..arcToPoint(const Offset(12, 3), radius: const Radius.circular(6)),
        p);
    _lines(c, p, [
      [10, 17, 11, 20, 13, 20, 14, 17]
    ]);
  }

  static void _sun(Canvas c, Paint p) {
    c.drawCircle(const Offset(12, 12), 4, p);
    _lines(c, p, [
      [12, 2, 12, 4],
      [12, 20, 12, 22],
      [2, 12, 4, 12],
      [20, 12, 22, 12],
      [5, 5, 6.5, 6.5],
      [17.5, 17.5, 19, 19],
      [5, 19, 6.5, 17.5],
      [17.5, 6.5, 19, 5],
    ]);
  }

  static void _passport(Canvas c, Paint p) {
    _box(c, p, 5, 3, 14, 18);
    c.drawCircle(const Offset(12, 10), 3, p);
    _lines(c, p, [
      [9, 16, 15, 16]
    ]);
  }

  static void _mountain(Canvas c, Paint p) {
    c.drawPath(
        Path()
          ..moveTo(2, 20)
          ..lineTo(9, 8)
          ..lineTo(13, 14)
          ..lineTo(16, 10)
          ..lineTo(22, 20)
          ..close(),
        p);
  }

  static void _backpack(Canvas c, Paint p) {
    c.drawPath(
        Path()
          ..moveTo(7, 9)
          ..arcToPoint(const Offset(17, 9), radius: const Radius.circular(5))
          ..lineTo(17, 20)
          ..lineTo(7, 20)
          ..close(),
        p);
    _lines(c, p, [
      [10, 4, 14, 4],
      [9, 14, 15, 14],
    ]);
  }
}
