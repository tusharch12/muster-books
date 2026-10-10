import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/attendance_entry.dart';
import '../../models/worker.dart';
import '../../providers/attendance_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/worker_avatar.dart';
import '../theme/status_style.dart';
import 'status_picker_sheet.dart';

/// One worker, one day.
///
/// Watches only its own cell of the grid ([entryForProvider]), so marking one
/// worker rebuilds one row rather than the whole list.
class WorkerMarkTile extends ConsumerWidget {
  const WorkerMarkTile({required this.worker, required this.date, super.key});

  final Worker worker;
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final entry = ref.watch(
      entryForProvider((workerId: worker.id, date: date)),
    );
    final dayStatus = ref.watch(dayStatusProvider(date));
    final role = ref.watch(roleProvider);
    final wage = ref.watch(currentWageProvider(worker.id));
    final symbol = ref.watch(currencySymbolProvider);
    final style = StatusPalette.of(context, entry?.status);
    final canMark = role.canMarkAttendance;
    final canEdit = dayStatus.canEdit && canMark;

    void explainReadOnly() {
      final message = !canMark
          ? 'You can view attendance but cannot mark it. Ask an admin to '
              'make changes.'
          : dayStatus.message;
      if (message == null) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(message)));
    }

    return Semantics(
      label: '${worker.name}, ${style.label}',
      button: true,
      child: InkWell(
        onTap: canEdit
            ? () => showStatusPicker(context, worker: worker, date: date)
            : explainReadOnly,
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: style.border, width: 5),
              bottom: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
          child: Row(
            children: [
              WorkerAvatar(worker: worker),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            worker.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (worker.code case final String code) ...[
                          const SizedBox(width: 6),
                          Text(
                            code,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFamily: 'IBM Plex Mono',
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    // Wage is a rate, not an attendance fact - gated on
                    // canViewWages specifically, independently of whether this
                    // role may mark attendance at all.
                    if (role.canViewWages) ...[
                      const SizedBox(height: 3),
                      Text(
                        wageHint(worker, wage, symbol),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    // Overtime is common in this business, so it lives on the
                    // row rather than two taps deep in the status sheet. It
                    // only appears once the day has a status: overtime cannot
                    // exist without one, and showing 25 dead steppers on an
                    // unmarked morning is noise. Removed outright (not just
                    // disabled) for a role that cannot mark attendance at
                    // all - there is nothing to step towards.
                    if (entry != null && canMark) ...[
                      const SizedBox(height: 4),
                      _OvertimeStepper(
                        worker: worker,
                        date: date,
                        otHours: entry.otHours,
                        enabled: canEdit,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 62,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusChip(status: entry?.status),
                    const SizedBox(height: 4),
                    Text(
                      style.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.05,
                        fontWeight: FontWeight.w600,
                        color: style.foreground,
                      ),
                    ),
                  ],
                ),
              ),
              if (canMark) _QuickMarkButton(worker: worker, date: date, entry: entry),
            ],
          ),
        ),
      ),
    );
  }
}

/// One-tap "they turned up" button. On a weekly off or a holiday it marks that
/// instead, because Present on a holiday is almost always a mis-tap.
class _QuickMarkButton extends ConsumerWidget {
  const _QuickMarkButton({
    required this.worker,
    required this.date,
    required this.entry,
  });

  final Worker worker;
  final DateTime date;
  final AttendanceEntry? entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dayStatus = ref.watch(dayStatusProvider(date));
    final bulk = ref.watch(bulkStatusProvider(date));
    final style = StatusPalette.of(context, bulk);
    final already = entry?.status == bulk;

    return Tooltip(
      message: 'Mark ${bulk.label.toLowerCase()}',
      child: IconButton(
        onPressed: !dayStatus.canEdit || already
            ? null
            : () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref
                      .read(attendanceControllerProvider)
                      .setStatus(workerId: worker.id, date: date, status: bulk);
                } on StateError catch (e) {
                  messenger
                    ..clearSnackBars()
                    ..showSnackBar(SnackBar(content: Text(e.message)));
                }
              },
        iconSize: 26,
        style: IconButton.styleFrom(
          backgroundColor: already ? style.background : null,
          foregroundColor: already ? style.foreground : null,
          side: BorderSide(
            color: already
                ? style.border
                : Theme.of(context).colorScheme.outlineVariant,
          ),
          minimumSize: const Size(46, 46),
        ),
        icon: Icon(already ? Icons.check_circle : Icons.check),
      ),
    );
  }
}

/// Inline overtime control: one tap per hour.
///
/// Steps in whole hours because that is how overtime is actually reported,
/// and reaching 3h should not cost six taps. Half hours remain available in
/// the status sheet, which is the precision path.
class _OvertimeStepper extends ConsumerWidget {
  const _OvertimeStepper({
    required this.worker,
    required this.date,
    required this.otHours,
    required this.enabled,
  });

  final Worker worker;
  final DateTime date;
  final double otHours;
  final bool enabled;

  /// A guard against a stuck finger, not a policy. Nobody works 13 hours of
  /// overtime in a day, and a runaway figure here becomes real money.
  static const double _maxHours = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final has = otHours > 0;

    Future<void> set(double hours) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await ref
            .read(attendanceControllerProvider)
            .setOvertime(
              workerId: worker.id,
              date: date,
              otHours: hours.clamp(0, _maxHours),
            );
      } on StateError catch (e) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    // The stepper sits inside the row's InkWell, so it must swallow every tap
    // that lands on it - including taps on a greyed-out button. Without this,
    // pressing minus at zero falls through to the row and opens the status
    // sheet, which is not remotely what the owner asked for.
    return GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(
            icon: Icons.remove,
            // Nothing to remove at zero, so the control reads as "at the floor"
            // rather than offering a tap that would do nothing.
            onTap: enabled && has ? () => set(otHours - 1) : null,
            tooltip: 'One hour less overtime',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Text(
              has ? 'OT ${Fmt.days(otHours)}h' : 'OT',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: has ? scheme.primary : scheme.onSurfaceVariant,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add,
            onTap: enabled && otHours < _maxHours
                ? () => set(otHours + 1)
                : null,
            tooltip: 'One hour more overtime',
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: onTap == null ? scheme.outlineVariant : scheme.outline,
            ),
          ),
          child: Icon(
            icon,
            size: 17,
            color: onTap == null ? scheme.outlineVariant : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
