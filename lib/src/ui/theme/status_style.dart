import 'package:flutter/material.dart';

import '../../core/enums.dart';

/// How one attendance state looks, everywhere in the app.
///
/// Colour is never the only signal: every swatch carries the status [code]
/// ("P", "HD", "WO", "--") so the register stays readable in greyscale, on a
/// scratched screen, or to a colour-blind owner.
@immutable
class StatusStyle {
  const StatusStyle({
    required this.code,
    required this.label,
    required this.background,
    required this.foreground,
    required this.border,
    required this.icon,
  });

  final String code;
  final String label;
  final Color background;
  final Color foreground;
  final Color border;
  final IconData icon;
}

/// Semantic families, matched to the design's fixed status palette:
///  * worked / paid  -> green
///  * partial        -> blue (half day), orange (unpaid leave)
///  * loss of pay    -> red
///  * non-working    -> violet (paid leave), grey (weekly off), gold (holiday)
///  * not marked     -> the weekly-off grey again, but never filled - see
///    [notMarked].
///
/// Unlike the rest of the theme, these nine colours are **identical in light
/// and dark mode** - that is a deliberate design decision, not an oversight.
/// Only the tinted background and border derived from them adapt to the
/// current surface.
abstract final class StatusPalette {
  static StatusStyle of(BuildContext context, AttendanceStatus? status) {
    if (status == null) return notMarked(context);

    final scheme = Theme.of(context).colorScheme;
    final seed = _colorOf(status);
    return StatusStyle(
      code: status.code,
      label: status.label,
      // ~13% of the status colour over the current surface - light enough
      // to tell statuses apart in a glance, not so strong it fights the text
      // colour sitting on top of it.
      background: Color.alphaBlend(seed.withValues(alpha: 0.13), scheme.surface),
      foreground: seed,
      border: seed.withValues(alpha: 0.32),
      icon: _iconOf(status),
    );
  }

  /// The missing record. Deliberately colourless, unfilled and dashed so it
  /// can never be mistaken for Absent - the one confusion this whole app is
  /// built to prevent. Shares [_weeklyOff]'s grey (the design's own choice),
  /// but the dashed, unfilled outline keeps it visually distinct regardless.
  static StatusStyle notMarked(BuildContext context) {
    return const StatusStyle(
      code: '--',
      label: 'Not marked',
      background: Colors.transparent,
      foreground: _weeklyOff,
      border: _weeklyOff,
      icon: Icons.help_outline_rounded,
    );
  }

  static Color _colorOf(AttendanceStatus status) => switch (status) {
        AttendanceStatus.present => _present,
        AttendanceStatus.halfDay => _halfDay,
        AttendanceStatus.absent => _absent,
        AttendanceStatus.paidLeave => _paidLeave,
        AttendanceStatus.unpaidLeave => _unpaidLeave,
        AttendanceStatus.weeklyOff => _weeklyOff,
        AttendanceStatus.holiday => _holiday,
        AttendanceStatus.doubleShift => _doubleShift,
      };

  // Used only by the bigger status-picker tiles, which have room for an icon
  // alongside the code and label - the compact chip (`StatusChip`) never
  // shows one, per the design.
  static IconData _iconOf(AttendanceStatus status) => switch (status) {
        AttendanceStatus.present => Icons.check_rounded,
        AttendanceStatus.doubleShift => Icons.done_all_rounded,
        AttendanceStatus.paidLeave => Icons.beach_access_rounded,
        AttendanceStatus.halfDay => Icons.hourglass_bottom_rounded,
        AttendanceStatus.absent => Icons.close_rounded,
        AttendanceStatus.unpaidLeave => Icons.money_off_rounded,
        AttendanceStatus.weeklyOff => Icons.weekend_rounded,
        AttendanceStatus.holiday => Icons.celebration_rounded,
      };

  static const Color _present = Color(0xFF1E8A4F);
  static const Color _halfDay = Color(0xFF1583A8);
  static const Color _absent = Color(0xFFD2413A);
  static const Color _paidLeave = Color(0xFF8368CB);
  static const Color _unpaidLeave = Color(0xFFC06A2E);
  static const Color _weeklyOff = Color(0xFF7E8D84);
  static const Color _holiday = Color(0xFFA98518);
  static const Color _doubleShift = Color(0xFF4A6AD0);
}

/// The compact status pill used wherever a mark needs to be shown inline:
/// Today rows, the muster legend, and anywhere else a single glance needs to
/// tell one status from another.
///
/// Deliberately just the code, in the mono face, on a flat tint - no icon,
/// no label stacked underneath. Where a caller wants the full label next to
/// it (the Today row does), that is the caller's own [Text], not part of
/// this widget.
class StatusChip extends StatelessWidget {
  const StatusChip({required this.status, this.dense = false, super.key});

  final AttendanceStatus? status;

  /// A smaller cut for tight spaces (the muster legend). The Today row uses
  /// the regular size, which is still small by the standards of the old
  /// icon-and-label badge this replaces, but needs to stay a comfortable
  /// thumb target since it opens the status picker.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final style = StatusPalette.of(context, status);
    final notMarked = status == null;

    final chip = Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(5),
        border: notMarked ? null : Border.all(color: style.border, width: 1),
      ),
      child: Text(
        style.code,
        style: TextStyle(
          fontFamily: 'IBM Plex Mono',
          fontSize: dense ? 10 : 11,
          height: 1.1,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
          color: style.foreground,
        ),
      ),
    );

    if (!notMarked) return chip;

    // Dashed instead of solid: a different outline style reads as a
    // different *kind* of thing even in a hurry, which is the point - this
    // must never be skimmable as just another status colour.
    return CustomPaint(
      painter: _DashedRRectPainter(color: style.border, radius: 5),
      child: chip,
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  static const double _dashWidth = 3;
  static const double _gapWidth = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final metric = (Path()..addRRect(rrect)).computeMetrics().single;
    var distance = 0.0;
    while (distance < metric.length) {
      final end = (distance + _dashWidth).clamp(0.0, metric.length);
      canvas.drawPath(metric.extractPath(distance, end), paint);
      distance = end + _gapWidth;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
