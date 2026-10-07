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

/// Semantic families:
///  * worked / paid  -> green
///  * partial        -> amber
///  * loss of pay    -> red
///  * non-working    -> blue
///  * not marked     -> neutral grey, outlined, never red
abstract final class StatusPalette {
  static StatusStyle of(BuildContext context, AttendanceStatus? status) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;

    if (status == null) return notMarked(context);

    ({Color bg, Color fg, Color br}) family(Color seed) {
      return dark
          ? (
              bg: Color.alphaBlend(seed.withValues(alpha: 0.26), scheme.surface),
              fg: _lighten(seed, 0.42),
              br: seed.withValues(alpha: 0.75),
            )
          : (
              bg: Color.alphaBlend(seed.withValues(alpha: 0.14), scheme.surface),
              fg: _darken(seed, 0.28),
              br: seed.withValues(alpha: 0.55),
            );
    }

    final (Color seed, IconData icon) = switch (status) {
      AttendanceStatus.present => (_green, Icons.check_rounded),
      AttendanceStatus.doubleShift => (_deepGreen, Icons.done_all_rounded),
      AttendanceStatus.paidLeave => (_teal, Icons.beach_access_rounded),
      AttendanceStatus.halfDay => (_amber, Icons.hourglass_bottom_rounded),
      AttendanceStatus.absent => (_red, Icons.close_rounded),
      AttendanceStatus.unpaidLeave => (_deepRed, Icons.money_off_rounded),
      AttendanceStatus.weeklyOff => (_blue, Icons.weekend_rounded),
      AttendanceStatus.holiday => (_violet, Icons.celebration_rounded),
    };

    final c = family(seed);
    return StatusStyle(
      code: status.code,
      label: status.label,
      background: c.bg,
      foreground: c.fg,
      border: c.br,
      icon: icon,
    );
  }

  /// The missing record. Deliberately colourless and dashed-looking so it can
  /// never be mistaken for Absent.
  static StatusStyle notMarked(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StatusStyle(
      code: '--',
      label: 'Not marked',
      background: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      foreground: scheme.onSurfaceVariant,
      border: scheme.outline,
      icon: Icons.help_outline_rounded,
    );
  }

  static const Color _green = Color(0xFF1E8E3E);
  static const Color _deepGreen = Color(0xFF0B6B2B);
  static const Color _teal = Color(0xFF00796B);
  static const Color _amber = Color(0xFFB26A00);
  static const Color _red = Color(0xFFC62828);
  static const Color _deepRed = Color(0xFF8E0000);
  static const Color _blue = Color(0xFF1565C0);
  static const Color _violet = Color(0xFF6A1B9A);

  static Color _darken(Color c, double amount) =>
      HSLColor.fromColor(c)
          .withLightness(
            (HSLColor.fromColor(c).lightness - amount).clamp(0.0, 1.0),
          )
          .toColor();

  static Color _lighten(Color c, double amount) =>
      HSLColor.fromColor(c)
          .withLightness(
            (HSLColor.fromColor(c).lightness + amount).clamp(0.0, 1.0),
          )
          .toColor();
}

/// A small square badge showing a status code. Used in rows and in the
/// muster-roll cells, so the two never drift apart visually.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    required this.status,
    this.size = 44,
    this.showIcon = true,
    super.key,
  });

  final AttendanceStatus? status;
  final double size;
  final bool showIcon;

  @override
  Widget build(BuildContext context) {
    final style = StatusPalette.of(context, status);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(
          color: style.border,
          width: status == null ? 1.6 : 1.2,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (showIcon && size >= 40)
            Icon(style.icon, size: size * 0.34, color: style.foreground),
          Text(
            style.code,
            maxLines: 1,
            style: TextStyle(
              fontSize: size * (style.code.length > 2 ? 0.26 : 0.30),
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: style.foreground,
            ),
          ),
        ],
      ),
    );
  }
}
