import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../providers/attendance_providers.dart';
import '../../providers/payroll_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../theme/status_style.dart';
import '../today/status_picker_sheet.dart';
import '../workers/worker_detail_screen.dart';
import 'muster_export.dart';
import 'muster_grid.dart';

/// The attendance register for a whole cycle, and the thing owners export.
class MusterScreen extends ConsumerWidget {
  const MusterScreen({super.key});

  static const _businessName = 'My Business';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cycleKey = ref.watch(selectedCycleKeyProvider);
    final musterAsync = ref.watch(musterProvider(cycleKey));
    final locked = ref.watch(cycleLockedProvider(cycleKey)).valueOrNull ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Register'),
        actions: [
          IconButton(
            tooltip: 'What do the codes mean?',
            icon: const Icon(Icons.help_outline),
            onPressed: () => _showLegend(context),
          ),
          IconButton(
            tooltip: 'Export or share',
            icon: const Icon(Icons.ios_share),
            onPressed: musterAsync.hasValue
                ? () => _showExportSheet(context, musterAsync.requireValue)
                : null,
          ),
        ],
      ),
      body: Column(
        children: [
          _CycleBar(cycleKey: cycleKey),
          if (locked)
            const NoticeBanner(
              message: 'This cycle has been paid and locked. The register is '
                  'read-only.',
              icon: Icons.lock_outline,
            ),
          Expanded(
            child: switch (musterAsync) {
              AsyncError(:final error) => ErrorState(
                  message: 'Could not build the register.\n$error',
                  onRetry: () => ref.invalidate(musterProvider(cycleKey)),
                ),
              AsyncLoading() when !musterAsync.hasValue =>
                const LoadingState(message: 'Building the register'),
              AsyncValue(:final value) when value!.isEmpty => EmptyState(
                  icon: Icons.table_chart_outlined,
                  title: 'Nobody on the books this cycle',
                  message: 'No worker was employed between '
                      '${Fmt.dayMedium.format(value.cycle.start)} and '
                      '${Fmt.dayMedium.format(value.cycle.end)}. Pick another '
                      'cycle, or add a worker first.',
                ),
              AsyncValue(:final value) => MusterGrid(
                  // A new grid per cycle: the scroll offsets of a 31-day
                  // cycle make no sense in a 28-day one.
                  key: ValueKey(cycleKey),
                  data: value!,
                  onWorkerTap: (worker) => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WorkerDetailScreen(workerId: worker.id),
                    ),
                  ),
                  onCellTap: (row, day) => _onCellTap(context, ref, row, day),
                ),
            },
          ),
        ],
      ),
    );
  }

  Future<void> _onCellTap(
    BuildContext context,
    WidgetRef ref,
    MusterRow row,
    DateTime day,
  ) async {
    final role = ref.read(roleProvider);
    if (!role.canMarkAttendance) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'You can view the register but cannot mark attendance. Ask '
              'an admin to make changes.',
            ),
          ),
        );
      return;
    }
    final dayStatus = ref.read(dayStatusProvider(day));
    if (!dayStatus.canEdit) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              dayStatus.message ?? 'This day cannot be changed.',
            ),
          ),
        );
      return;
    }
    await showStatusPicker(context, worker: row.worker, date: day);
  }

  void _showLegend(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Codes used in the register',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              for (final s in AttendanceStatus.values)
                _LegendRow(status: s, note: _statusNote(s)),
              const _LegendRow(
                status: null,
                note: 'No record was made. Not an absence, and nothing is '
                    'deducted for it.',
              ),
              const SizedBox(height: 10),
              Text(
                'A cell showing / means the worker had not joined yet, or had '
                'already left.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _statusNote(AttendanceStatus s) => switch (s) {
        AttendanceStatus.present => 'A full day worked.',
        AttendanceStatus.halfDay => 'Half a day worked, half a day lost.',
        AttendanceStatus.absent => 'Did not come in. Unpaid.',
        AttendanceStatus.paidLeave => 'Away, but paid.',
        AttendanceStatus.unpaidLeave => 'Away, unpaid.',
        AttendanceStatus.weeklyOff => 'The weekly rest day.',
        AttendanceStatus.holiday => 'A declared holiday.',
        AttendanceStatus.doubleShift =>
          'Two shifts in one day. Daily-wage workers only.',
      };

  Future<void> _showExportSheet(BuildContext context, MusterData data) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Share as PDF'),
              subtitle: const Text('Best for WhatsApp and for printing'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await _guard(context, () async {
                  final bytes = await MusterExport.buildPdf(
                    data,
                    businessName: _businessName,
                  );
                  await MusterExport.share(
                    bytes: bytes,
                    filename:
                        '${MusterExport.fileStem(data, _businessName)}.pdf',
                    text: 'Attendance register '
                        '${Fmt.cycleLabel(data.cycle.key)}',
                  );
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.table_view_outlined),
              title: const Text('Share as CSV'),
              subtitle: const Text('Opens in Excel or Google Sheets'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await _guard(context, () async {
                  final csv = MusterExport.buildCsv(
                    data,
                    businessName: _businessName,
                  );
                  await MusterExport.share(
                    bytes: Uint8List.fromList(utf8.encode(csv)),
                    filename:
                        '${MusterExport.fileStem(data, _businessName)}.csv',
                    text: 'Attendance register '
                        '${Fmt.cycleLabel(data.cycle.key)}',
                  );
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.print_outlined),
              title: const Text('Print or preview'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await _guard(context, () async {
                  await Printing.layoutPdf(
                    onLayout: (_) => MusterExport.buildPdf(
                      data,
                      businessName: _businessName,
                    ),
                    name: MusterExport.fileStem(data, _businessName),
                  );
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Export touches the file system and the share sheet, both of which can
  /// fail on a device. Say so plainly instead of swallowing it.
  Future<void> _guard(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } catch (e) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Could not finish the export. $e',
            ),
          ),
        );
    }
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.status, required this.note});

  final AttendanceStatus? status;
  final String note;

  @override
  Widget build(BuildContext context) {
    final style = StatusPalette.of(context, status);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          StatusBadge(status: status, size: 38, showIcon: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  style.label,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  note,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CycleBar extends ConsumerWidget {
  const _CycleBar({required this.cycleKey});

  final String cycleKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cycles = ref.watch(recentCyclesProvider);
    final cycle = ref.watch(cycleByKeyProvider(cycleKey));
    final index = cycles.indexWhere((c) => c.key == cycleKey);
    final scheme = Theme.of(context).colorScheme;
    final workers = ref.watch(workersInCycleProvider(cycleKey));

    void go(int delta) {
      final next = index + delta;
      if (next < 0 || next >= cycles.length) return;
      ref.read(selectedCycleKeyProvider.notifier).set(cycles[next].key);
    }

    return Material(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Older cycle',
              onPressed: index < cycles.length - 1 ? () => go(1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: InkWell(
                onTap: () => _pickCycle(context, ref, cycles),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            Fmt.cycleLabel(cycleKey),
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Icon(
                            Icons.arrow_drop_down,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      Text(
                        '${Fmt.cycleRange(cycle)}  -  ${workers.length} workers'
                        '  -  ${cycle.dayCount} days',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Newer cycle',
              onPressed: index > 0 ? () => go(-1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCycle(
    BuildContext context,
    WidgetRef ref,
    List<AttendanceCycle> cycles,
  ) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in cycles)
              ListTile(
                selected: c.key == cycleKey,
                title: Text(Fmt.cycleLabel(c.key)),
                subtitle: Text(Fmt.cycleRange(c)),
                onTap: () => Navigator.of(context).pop(c.key),
              ),
          ],
        ),
      ),
    );
    if (picked != null) {
      ref.read(selectedCycleKeyProvider.notifier).set(picked);
    }
  }
}
