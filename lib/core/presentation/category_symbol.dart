import 'package:flutter/material.dart';
import 'category_icons.dart';

/// Shared food artwork: picker, inventory and billing use the same renderer.
class CategorySymbol extends StatelessWidget {
  const CategorySymbol({
    super.key,
    required this.iconKey,
    this.size = 24,
    this.color,
  });
  final String? iconKey;
  final double size;
  final Color? color;
  static const illustrated = {
    'biryani',
    'fried_rice',
    'rice_curry',
    'koththu',
    'roti',
    'hoppers',
    'string_hoppers',
    'pittu',
    'curry',
    'pudding',
    'rolls',
    'sandwich',
    'fries',
    'milkshake',
    'iced_coffee',
    'milk',
    'devilled',
    'chicken',
    'fish',
    'prawns',
    'beef',
    'pork',
  };
  @override
  Widget build(BuildContext context) {
    final choice = CategoryIcons.resolve(iconKey);
    final tint = color ?? IconTheme.of(context).color ?? Colors.white;
    if (!illustrated.contains(choice.key)) {
      return Icon(choice.icon, size: size, color: tint);
    }
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: FoodSymbolPainter(choice.key, tint)),
    );
  }
}

class FoodSymbolPainter extends CustomPainter {
  const FoodSymbolPainter(this.kind, this.color);
  final String kind;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: .20);
    void path(Path path, {bool filled = false}) {
      if (filled) canvas.drawPath(path, fill);
      canvas.drawPath(path, pen);
    }

    void oval(double x, double y, double w, double h, {bool filled = false}) {
      final rect = Rect.fromCenter(center: Offset(x, y), width: w, height: h);
      if (filled) canvas.drawOval(rect, fill);
      canvas.drawOval(rect, pen);
    }

    void line(double x, double y, double x2, double y2) =>
        canvas.drawLine(Offset(x, y), Offset(x2, y2), pen);
    void dot(double x, double y, [double r = 1.7]) =>
        canvas.drawCircle(Offset(x, y), r, Paint()..color = color);
    void box(double x, double y, double w, double h, [double radius = 3]) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(radius),
      );
      canvas.drawRRect(rect, fill);
      canvas.drawRRect(rect, pen);
    }

    void plate() => oval(32, 47, 50, 13);
    void drumstick() {
      path(
        Path()
          ..moveTo(34, 34)
          ..cubicTo(23, 39, 17, 28, 22, 20)
          ..cubicTo(28, 10, 42, 13, 43, 22)
          ..cubicTo(44, 28, 40, 31, 34, 34),
        filled: true,
      );
      line(35, 33, 46, 44);
      line(40, 30, 50, 40);
      oval(49, 45, 8, 8);
      oval(53, 40, 8, 8);
    }

    switch (kind) {
      case 'biryani':
      case 'fried_rice':
        plate();
        path(
          Path()
            ..moveTo(11, 43)
            ..cubicTo(12, 14, 49, 12, 53, 43)
            ..close(),
          filled: true,
        );
        for (var i = 0; i < 14; i++) {
          final x = 18.0 + (i * 11 % 28);
          final y = 29.0 + (i * 7 % 12);
          line(x, y, x + 3, y - 1);
        }
        if (kind == 'biryani') {
          oval(19, 36, 11, 15, filled: true);
          dot(19, 36, 2.6);
          oval(38, 23, 17, 12, filled: true);
          line(44, 20, 51, 12);
          dot(51, 12, 2.8);
        } else {
          dot(20, 24);
          dot(35, 23);
          dot(46, 36);
        }
      case 'rice_curry':
        oval(32, 37, 53, 37);
        path(
          Path()
            ..moveTo(11, 42)
            ..cubicTo(11, 20, 32, 19, 32, 42)
            ..close(),
          filled: true,
        );
        line(17, 32, 20, 30);
        line(24, 34, 27, 32);
        for (final p in [
          const Offset(41, 25),
          const Offset(46, 38),
          const Offset(36, 48),
        ]) {
          oval(p.dx, p.dy, 13, 10, filled: true);
          dot(p.dx, p.dy, 2);
        }
      case 'koththu':
        plate();
        box(8, 9, 11, 15, 1);
        line(16, 24, 27, 38);
        box(45, 9, 11, 15, 1);
        line(48, 24, 38, 38);
        for (var i = 0; i < 12; i++) {
          final x = 13.0 + (i * 13 % 35);
          final y = 31.0 + (i * 7 % 12);
          path(
            Path()
              ..moveTo(x, y)
              ..lineTo(x + 6, y + 1)
              ..lineTo(x + 3, y + 5)
              ..close(),
            filled: true,
          );
        }
      case 'roti':
        plate();
        oval(32, 31, 45, 31, filled: true);
        path(
          Path()
            ..moveTo(15, 32)
            ..quadraticBezierTo(30, 20, 48, 30),
        );
        for (final p in [
          const Offset(23, 26),
          const Offset(38, 32),
          const Offset(28, 38),
          const Offset(43, 26),
        ]) {
          dot(p.dx, p.dy);
        }
      case 'hoppers':
        path(
          Path()
            ..moveTo(8, 25)
            ..quadraticBezierTo(32, 58, 56, 25)
            ..quadraticBezierTo(32, 42, 8, 25)
            ..close(),
          filled: true,
        );
        oval(32, 25, 48, 20);
        oval(32, 27, 20, 13, filled: true);
        dot(32, 27, 4);
      case 'string_hoppers':
        plate();
        for (var j = 0; j < 3; j++) {
          final x = 18.0 + j * 13;
          final y = 36.0 - (j == 1 ? 9 : 0);
          oval(x, y, 23, 14, filled: true);
          for (var i = 0; i < 4; i++) {
            path(
              Path()
                ..moveTo(x - 8, y - 3 + i * 2)
                ..quadraticBezierTo(x, y - 7 + i * 3, x + 8, y - 2 + i * 2),
            );
          }
        }
      case 'pittu':
        plate();
        for (var i = 0; i < 3; i++) {
          final x = 17.0 + i * 15;
          box(x - 6, 19 + i * 3, 12, 25 - i * 3, 2);
          oval(x, 19 + i * 3, 12, 5, filled: true);
          line(x - 3, 28, x + 2, 28);
          line(x - 2, 35, x + 3, 35);
        }
      case 'curry':
      case 'devilled':
        path(
          Path()
            ..moveTo(10, 30)
            ..quadraticBezierTo(15, 52, 44, 45)
            ..lineTo(51, 30)
            ..close(),
          filled: true,
        );
        line(49, 34, 59, 25);
        line(8, 31, 5, 31);
        for (var i = 0; i < 5; i++) {
          box(15 + i * 6, 25 - (i % 2) * 5, 7, 7, 2);
        }
        if (kind == 'devilled') {
          // Curved chilli with its stem makes spicy/devilled dishes distinct.
          path(
            Path()
              ..moveTo(33, 16)
              ..quadraticBezierTo(46, 17, 48, 7)
              ..quadraticBezierTo(48, 26, 33, 22)
              ..close(),
            filled: true,
          );
          path(
            Path()
              ..moveTo(33, 17)
              ..quadraticBezierTo(30, 13, 34, 10),
          );
        } else {
          line(21, 17, 21, 11);
          line(29, 16, 29, 10);
        }
      case 'chicken':
        drumstick();
      case 'fish':
        path(
          Path()
            ..moveTo(10, 32)
            ..quadraticBezierTo(29, 9, 45, 30)
            ..lineTo(56, 20)
            ..lineTo(56, 44)
            ..lineTo(45, 34)
            ..quadraticBezierTo(28, 55, 10, 32)
            ..close(),
          filled: true,
        );
        dot(21, 29);
        path(
          Path()
            ..moveTo(32, 24)
            ..quadraticBezierTo(39, 31, 32, 40),
        );
      case 'prawns':
        path(
          Path()
            ..moveTo(43, 19)
            ..cubicTo(16, 2, 4, 34, 20, 45)
            ..cubicTo(34, 55, 51, 35, 38, 31)
            ..cubicTo(32, 28, 22, 41, 19, 29)
            ..quadraticBezierTo(18, 17, 34, 21),
          filled: true,
        );
        line(38, 18, 56, 12);
        line(39, 22, 56, 23);
        dot(40, 18);
        line(13, 23, 22, 24);
        line(13, 34, 22, 31);
        line(22, 43, 27, 35);
        path(
          Path()
            ..moveTo(36, 34)
            ..lineTo(46, 38)
            ..lineTo(41, 43),
        );
      case 'beef':
      case 'pork':
        path(
          Path()
            ..moveTo(14, 20)
            ..cubicTo(24, 7, 40, 18, 48, 30)
            ..cubicTo(62, 51, 33, 58, 17, 45)
            ..quadraticBezierTo(5, 35, 14, 20)
            ..close(),
          filled: true,
        );
        oval(29, 30, 15, 12);
        path(
          Path()
            ..moveTo(18, 40)
            ..quadraticBezierTo(32, 47, 46, 40),
        );
        if (kind == 'pork') {
          line(35, 21, 44, 29);
          line(40, 33, 48, 36);
        }
      case 'rolls':
        canvas.save();
        canvas.translate(32, 32);
        canvas.rotate(-.5);
        box(-22, -10, 44, 20, 8);
        line(-12, -7, -12, 7);
        line(12, -7, 12, 7);
        canvas.restore();
      case 'sandwich':
        path(
          Path()
            ..moveTo(10, 43)
            ..lineTo(32, 14)
            ..lineTo(54, 43)
            ..close(),
          filled: true,
        );
        path(
          Path()
            ..moveTo(10, 48)
            ..lineTo(54, 48)
            ..lineTo(51, 44),
        );
        line(20, 37, 44, 37);
      case 'fries':
        for (var i = 0; i < 5; i++) {
          box(15 + i * 7, 10 + (i % 2) * 6, 5, 30, 1);
        }
        path(
          Path()
            ..moveTo(10, 30)
            ..lineTo(17, 54)
            ..lineTo(48, 54)
            ..lineTo(54, 30)
            ..quadraticBezierTo(32, 42, 10, 30)
            ..close(),
          filled: true,
        );
      case 'pudding':
        plate();
        path(
          Path()
            ..moveTo(14, 43)
            ..lineTo(20, 20)
            ..quadraticBezierTo(32, 14, 44, 20)
            ..lineTo(50, 43)
            ..close(),
          filled: true,
        );
        oval(32, 20, 24, 8);
        path(
          Path()
            ..moveTo(21, 23)
            ..lineTo(24, 30)
            ..lineTo(28, 24),
        );
      case 'milkshake':
      case 'iced_coffee':
      case 'milk':
        path(
          Path()
            ..moveTo(17, 21)
            ..lineTo(22, 54)
            ..lineTo(43, 54)
            ..lineTo(48, 21)
            ..close(),
          filled: true,
        );
        line(18, 21, 48, 21);
        if (kind != 'milk') {
          line(36, 26, 43, 7);
          line(43, 7, 52, 7);
        }
        if (kind == 'milkshake') {
          path(
            Path()
              ..moveTo(17, 21)
              ..quadraticBezierTo(9, 14, 23, 14)
              ..quadraticBezierTo(23, 4, 33, 11)
              ..quadraticBezierTo(46, 9, 48, 21),
            filled: true,
          );
          dot(31, 10, 2.5);
        } else if (kind == 'iced_coffee') {
          box(24, 28, 8, 8, 1);
          box(35, 37, 7, 7, 1);
        } else {
          path(
            Path()
              ..moveTo(20, 32)
              ..quadraticBezierTo(32, 27, 45, 32),
          );
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FoodSymbolPainter oldDelegate) =>
      kind != oldDelegate.kind || color != oldDelegate.color;
}
