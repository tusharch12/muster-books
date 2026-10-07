import 'package:flutter/material.dart';

import '../../core/enums.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import 'formatters.dart';

/// Initials, or the photo once photos exist. Deterministic colour per worker
/// so the same face is always the same colour in a long list.
class WorkerAvatar extends StatelessWidget {
  const WorkerAvatar({required this.worker, this.size = 46, super.key});

  final Worker worker;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hue = (worker.id.hashCode.abs() % 360).toDouble();
    final bg = HSLColor.fromAHSL(
      1,
      hue,
      0.35,
      scheme.brightness == Brightness.dark ? 0.32 : 0.86,
    ).toColor();
    final fg = HSLColor.fromAHSL(
      1,
      hue,
      0.55,
      scheme.brightness == Brightness.dark ? 0.88 : 0.22,
    ).toColor();

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: worker.archived
            ? Border.all(color: scheme.outline, width: 1.5)
            : null,
      ),
      child: Text(
        initialsOf(worker.name),
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    return parts.first.substring(0, 1).toUpperCase();
  }
  return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
      .toUpperCase();
}

/// `Monthly - ₹18,000` / `Daily - ₹650 a day`. One sentence, both wage types,
/// no jargon.
String wageHint(Worker worker, Wage? wage, String symbol) {
  final type = worker.wageType == WageType.monthly ? 'Monthly' : 'Daily';
  if (wage == null) return '$type - rate not set';
  return switch (worker.wageType) {
    WageType.monthly => '$type - ${Fmt.money(wage.amount, symbol)} a month',
    WageType.daily => '$type - ${Fmt.money(wage.amount, symbol)} a day',
  };
}

/// Small outlined chip used for wage type and other metadata.
class MetaChip extends StatelessWidget {
  const MetaChip({
    required this.label,
    this.icon,
    this.color,
    super.key,
  });

  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}
