import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/worker.dart';
import '../../providers/attendance_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../theme/status_style.dart';

/// Quick status picker for one worker on one day.
///
/// Chosen over tap-to-cycle: there are eight statuses, so cycling costs up to
/// seven taps and forces the owner to re-read the badge after each one. This
/// sheet is always two taps, every target is thumb-sized and labelled, and
/// overtime lives in the same place.
Future<void> showStatusPicker(
  BuildContext context, {
  required Worker worker,
  required DateTime date,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _StatusPickerSheet(worker: worker, date: date),
  );
}

class _StatusPickerSheet extends ConsumerWidget {
  const _StatusPickerSheet({required this.worker, required this.date});

  final Worker worker;
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final entry =
        ref.watch(entryForProvider((workerId: worker.id, date: date)));
    final dayStatus = ref.watch(dayStatusProvider(date));
    final holiday = ref.watch(holidayOnProvider(date));
    final controller = ref.read(attendanceControllerProvider);
    final statuses = statusesFor(worker);

    final messenger = ScaffoldMessenger.of(context);

    Future<void> pick(AttendanceStatus status) async {
      try {
        await controller.setStatus(
          workerId: worker.id,
          date: date,
          status: status,
          reason: dayStatus.block == DayBlock.backdated
              ? 'Backdated edit'
              : null,
        );
      } on StateError catch (e) {
        // The repository is the last line of defence on a locked cycle, even
        // though the UI should never let us get here.
        messenger
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
      if (context.mounted) Navigator.of(context).pop();
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              worker.name,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              '${Fmt.relativeDay(date)}  -  ${Fmt.dayMedium.format(date)}'
              '${holiday == null ? '' : '  -  ${holiday.name}'}',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            _StatusGrid(
              statuses: statuses,
              selected: entry?.status,
              onPick: dayStatus.canEdit ? pick : null,
            ),
            const SizedBox(height: 18),
            _OvertimeEditor(worker: worker, date: date),
            if (entry != null && dayStatus.canEdit) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await controller.clear(
                    workerId: worker.id,
                    date: date,
                    reason: 'Cleared from picker',
                  );
                  if (context.mounted) Navigator.of(context).pop();
                },
                icon: const Icon(Icons.backspace_outlined),
                label: const Text('Clear mark'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Clearing returns the day to Not marked. That is not the '
                  'same as Absent and will not cut any pay.',
                  style: text.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusGrid extends StatelessWidget {
  const _StatusGrid({
    required this.statuses,
    required this.selected,
    required this.onPick,
  });

  final List<AttendanceStatus> statuses;
  final AttendanceStatus? selected;
  final Future<void> Function(AttendanceStatus)? onPick;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final columns = constraints.maxWidth > 420 ? 4 : 3;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final s in statuses)
              SizedBox(
                width: width,
                child: _StatusButton(
                  status: s,
                  selected: s == selected,
                  onTap: onPick == null ? null : () => onPick!(s),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StatusButton extends StatelessWidget {
  const _StatusButton({
    required this.status,
    required this.selected,
    required this.onTap,
  });

  final AttendanceStatus status;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = StatusPalette.of(context, status);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? style.background : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 88,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? style.border : scheme.outlineVariant,
              width: selected ? 2.4 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(style.icon, color: style.foreground, size: 22),
              const SizedBox(height: 2),
              Text(
                status.code,
                style: TextStyle(
                  fontFamily: 'IBM Plex Mono',
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                  color: style.foreground,
                ),
              ),
              Text(
                status.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.1,
                  color: selected
                      ? style.foreground
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Overtime hours, in half-hour steps, with no keyboard.
///
/// Deliberately disabled until the day has a status: adding overtime to an
/// unmarked day would force the app to invent a status, and inventing Present
/// is exactly the silent error this app exists to prevent.
class _OvertimeEditor extends ConsumerWidget {
  const _OvertimeEditor({required this.worker, required this.date});

  final Worker worker;
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final entry =
        ref.watch(entryForProvider((workerId: worker.id, date: date)));
    final dayStatus = ref.watch(dayStatusProvider(date));
    final enabled = entry != null && dayStatus.canEdit;
    final hours = entry?.otHours ?? 0;

    Future<void> change(double delta) {
      final next = (hours + delta).clamp(0.0, 16.0);
      return ref.read(attendanceControllerProvider).setOvertime(
            workerId: worker.id,
            date: date,
            otHours: next,
          );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Overtime',
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  enabled
                      ? 'Can be added on any status, even a holiday.'
                      : 'Pick a status first, then add overtime.',
                  style: text.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton.outlined(
            onPressed: enabled && hours > 0 ? () => change(-0.5) : null,
            icon: const Icon(Icons.remove),
            tooltip: 'Less overtime',
          ),
          SizedBox(
            width: 58,
            child: Text(
              Fmt.hours(hours),
              textAlign: TextAlign.center,
              style: text.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton.filledTonal(
            onPressed: enabled ? () => change(0.5) : null,
            icon: const Icon(Icons.add),
            tooltip: 'More overtime',
          ),
        ],
      ),
    );
  }
}
