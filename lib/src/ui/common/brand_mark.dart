import 'package:flutter/material.dart';

/// The Hazri Khata mark: a ledger book, ruled like the Register screen,
/// crossed by the same checkmark stroke used on every "Present" chip in the
/// app. Drawn with [CustomPainter] rather than a bundled image so it stays
/// crisp at any size and follows the theme's own colour, the same way every
/// other icon in this app already does.
///
/// See `assets/icon/icon.png` / `icon_foreground.png` for the matching app
/// icon - this widget and those PNGs are the same mark, kept in sync by
/// hand. If one changes, change the other.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 48, this.color});

  final double size;

  /// Defaults to the theme's primary colour - the same accent used
  /// everywhere else in the app for "paid" and "present".
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BrandMarkPainter(resolved)),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter(this.color);

  final Color color;

  /// Geometry is lifted directly from the 128x128 source mark (see the
  /// design artifact this shipped from) so this painter and the generated
  /// app icons are the same drawing at two different scales.
  static const double _unit = 128;

  @override
  void paint(Canvas canvas, Size size) {
    // Defensive against whatever box this ends up laid out in - a parent
    // with CrossAxisAlignment.stretch (as the login form's Column has)
    // forces a SizedBox's width to its own regardless of the width the
    // SizedBox asked for, which once sent this mark's scale into the
    // hundreds and bled it across the whole screen. Clipping to the actual
    // canvas bounds means a future layout mistake stays visually contained
    // instead of spilling into neighbouring widgets, and deriving scale
    // from the *smaller* dimension keeps the mark square and centred
    // rather than stretched, however this box ends up shaped.
    canvas.clipRect(Offset.zero & size);
    final scale = (size.width < size.height ? size.width : size.height) / _unit;
    final dx = (size.width - _unit * scale) / 2;
    final dy = (size.height - _unit * scale) / 2;
    canvas.translate(dx, dy);
    double s(double v) => v * scale;

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Book outline.
    final bookRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(s(10), s(20), s(118), s(112)),
      Radius.circular(s(10)),
    );
    canvas.drawRRect(
      bookRect,
      strokePaint..strokeWidth = s(5),
    );

    // Spine.
    canvas.drawLine(
      Offset(s(64), s(24)),
      Offset(s(64), s(108)),
      Paint()
        ..color = color.withValues(alpha: 0.55)
        ..strokeWidth = s(3.5)
        ..strokeCap = StrokeCap.round,
    );

    // Ruled "page" lines, either side of the spine.
    final rulePaint = Paint()
      ..color = color.withValues(alpha: 0.4)
      ..strokeWidth = s(3)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s(24), s(84)), Offset(s(52), s(84)), rulePaint);
    canvas.drawLine(Offset(s(24), s(94)), Offset(s(46), s(94)), rulePaint);
    canvas.drawLine(Offset(s(76), s(84)), Offset(s(104), s(84)), rulePaint);
    canvas.drawLine(Offset(s(76), s(94)), Offset(s(98), s(94)), rulePaint);

    // Checkmark.
    final checkPath = Path()
      ..moveTo(s(34), s(54))
      ..lineTo(s(56), s(74))
      ..lineTo(s(98), s(32));
    canvas.drawPath(
      checkPath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s(9)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
