import 'package:flutter/widgets.dart';

/// The site's mark of what needs premium: the looped P of its logo on a disc. Drawn, as the
/// site only has it as an SVG.
class PremiumIcon extends StatelessWidget {
  const PremiumIcon({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size.square(20), painter: _PremiumPainter());
}

class _PremiumPainter extends CustomPainter {
  const _PremiumPainter();

  static const Color _disc = Color(0xFFDF14E1);
  static const Color _letter = Color(0xFFFFFFFF);

  /// In a box of 24 units: the bowl, down the stem, around the loop below and back up.
  static final Path _line = Path()
    ..moveTo(13.2, 13.3)
    ..cubicTo(15.6, 12.8, 17.9, 10.2, 17.9, 7.4)
    ..cubicTo(17.9, 5.6, 16.9, 4.5, 15.3, 4.5)
    ..cubicTo(12.6, 4.5, 10.3, 8, 9.3, 11.4)
    ..cubicTo(8.4, 13.9, 7.8, 15.4, 7.8, 17.2)
    ..cubicTo(7.8, 19.1, 8.5, 20, 9.6, 20)
    ..cubicTo(10.7, 20, 11.4, 19.1, 11.4, 17.4)
    ..cubicTo(11.4, 15, 10.4, 13, 8.7, 12);

  /// The stroke the letter starts with.
  static final Path _nib = Path()
    ..moveTo(9.5, 10.4)
    ..lineTo(4.4, 12.1)
    ..quadraticBezierTo(3.9, 12.5, 4.4, 13)
    ..lineTo(7.4, 15.2)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawCircle(const Offset(12, 12), 12, Paint()..color = _disc);
    canvas.drawPath(_nib, Paint()..color = _letter);
    canvas.drawPath(
      _line,
      Paint()
        ..color = _letter
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_PremiumPainter oldDelegate) => false;
}
