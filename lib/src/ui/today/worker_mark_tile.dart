import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/attendance_entry.dart';
import '../../models/worker.dart';
import '../../providers/attendance_providers.dart';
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
  const WorkerMarkTile({
    required this.worker,
    required this.date,
    super.key,
  });

  final Worker worker;
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final entry =
        ref.watch(entryForProvider((workerId: worker.id, date: date)));
    final dayStatus = ref.watch(dayStatusProvider(date));
    final wage = ref.watch(currentWageProvider(worker.id));
    final symbol = ref.watch(currencySymbolProvider);
    final style = StatusPalette.of(context, entry?.status);
    final canEdit = dayStatus.canEdit;

    void explainReadOnly() {
      final message = dayStatus.message;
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
                            style: text.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (worker.code case final String code) ...[
                          const SizedBox(width: 6),
                          Text(
                            code,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            wageHint(worker, wage, symbol),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                        if ((entry?.otHours ?? 0) > 0) ...[
                          const SizedBox(width: 6),
                          MetaChip(
                            label: 'OT ${Fmt.days(entry!.otHours)}h',
                            icon: Icons.schedule,
                            color: scheme.primary,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 62,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusBadge(status: entry?.status, size: 42),
                    const SizedBox(height: 2),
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
              _QuickMarkButton(worker: worker, date: date, entry: entry),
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
                  await ref.read(attendanceControllerProvider).setStatus(
                        workerId: worker.id,
                        date: date,
                        status: bulk,
                      );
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
