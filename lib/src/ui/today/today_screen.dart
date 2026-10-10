import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../models/worker.dart';
import '../../providers/attendance_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../common/worker_avatar.dart';
import 'worker_mark_tile.dart';

/// The screen the owner opens the app for.
///
/// Everything here is tuned for one job: get today's attendance marked in
/// under a minute, with nobody silently missed.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = ref.watch(selectedDateProvider);
    final workersAsync = ref.watch(allWorkersProvider);
    final dayAsync = ref.watch(dayEntriesProvider(date));
    final dayStatus = ref.watch(dayStatusProvider(date));
    final holiday = ref.watch(holidayOnProvider(date));
    final role = ref.watch(roleProvider);
    final isToday = date == dateOnly(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance'),
        actions: [
          if (!isToday)
            TextButton.icon(
              onPressed: () => ref.read(selectedDateProvider.notifier).today(),
              icon: const Icon(Icons.today_outlined),
              label: const Text('Today'),
            ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(sessionRepositoryProvider).signOut(),
          ),
        ],
      ),
      body: Column(
        children: [
          _DateStrip(date: date, holidayName: holiday?.name),
          if (!role.canMarkAttendance)
            const NoticeBanner(
              tone: NoticeTone.info,
              icon: Icons.visibility_outlined,
              message: 'You can view attendance but cannot mark it. Ask an '
                  'admin to make changes.',
            ),
          if (dayStatus.message case final String message)
            NoticeBanner(
              message: message,
              icon: switch (dayStatus.block) {
                DayBlock.future => Icons.schedule_outlined,
                DayBlock.cycleLocked => Icons.lock_outline,
                DayBlock.tooOld => Icons.history_toggle_off,
                _ => Icons.edit_calendar_outlined,
              },
              tone: switch (dayStatus.block) {
                DayBlock.backdated => NoticeTone.warning,
                DayBlock.none => NoticeTone.info,
                _ => NoticeTone.danger,
              },
            ),
          Expanded(
            child: switch (workersAsync) {
              AsyncError(:final error) => ErrorState(
                  message: 'Could not load your workers.\n$error',
                  onRetry: () => ref.invalidate(allWorkersProvider),
                ),
              AsyncLoading() when !workersAsync.hasValue =>
                const LoadingState(message: 'Loading workers'),
              _ => _DayBody(date: date, dayHasLoaded: dayAsync.hasValue),
            },
          ),
        ],
      ),
    );
  }
}

/// Date navigation: big arrows for yesterday/tomorrow, tap the middle to pick
/// any date. Forward is disabled on today, because tomorrow cannot be marked.
class _DateStrip extends ConsumerWidget {
  const _DateStrip({required this.date, this.holidayName});

  final DateTime date;
  final String? holidayName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final settings = ref.watch(settingsProvider);
    final cycle = ref.watch(cycleForDateProvider(date));
    final today = dateOnly(DateTime.now());
    final canGoForward = date.isBefore(today);
    final isWeeklyOff = settings.isWeeklyOff(date);

    Future<void> pick() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(today.year - 2),
        lastDate: today,
        helpText: 'Pick a date to mark',
      );
      if (picked != null) {
        ref.read(selectedDateProvider.notifier).set(picked);
      }
    }

    return Material(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              onPressed: () =>
                  ref.read(selectedDateProvider.notifier).shift(-1),
              iconSize: 30,
              tooltip: 'Previous day',
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: InkWell(
                onTap: pick,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            Fmt.relativeDay(date),
                            style: text.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.arrow_drop_down,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      Text(
                        '${Fmt.dayFull.format(date)}  -  cycle ${Fmt.cycleRange(cycle)}',
                        textAlign: TextAlign.center,
                        style: text.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      if (holidayName != null || isWeeklyOff)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: MetaChip(
                            label: holidayName ?? 'Weekly off',
                            icon: holidayName != null
                                ? Icons.celebration_outlined
                                : Icons.weekend_outlined,
                            color: scheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: canGoForward
                  ? () => ref.read(selectedDateProvider.notifier).shift(1)
                  : null,
              iconSize: 30,
              tooltip: canGoForward ? 'Next day' : 'Tomorrow cannot be marked',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBody extends ConsumerWidget {
  const _DayBody({required this.date, required this.dayHasLoaded});

  final DateTime date;
  final bool dayHasLoaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workers = ref.watch(markableWorkersProvider(date));
    final offBooks = ref.watch(_offBooksProvider(date));

    if (workers.isEmpty) {
      return EmptyState(
        icon: Icons.groups_outlined,
        title: offBooks.isEmpty ? 'No workers yet' : 'Nobody on the books',
        message: offBooks.isEmpty
            ? 'Add your workers from the Workers tab and they will appear here '
                'every day, ready to mark.'
            : 'None of your workers had joined on '
                '${Fmt.dayMedium.format(date)}. Try a later date.',
      );
    }

    if (!dayHasLoaded) {
      return const LoadingState(message: "Loading today's marks");
    }

    return Column(
      children: [
        _MarkAllPanel(date: date),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.zero,
            itemCount: workers.length + (offBooks.isEmpty ? 0 : 1),
            itemBuilder: (context, index) {
              if (index >= workers.length) {
                return _OffBooksSection(date: date, workers: offBooks);
              }
              final worker = workers[index];
              return WorkerMarkTile(
                // Keyed by worker *and* day: moving to another date must not
                // let a row keep the previous day's element state.
                key: ValueKey('${worker.id}_${dateKeyOf(date)}'),
                worker: worker,
                date: date,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Workers who exist but may not be marked on this date.
final _offBooksProvider = Provider.family<List<Worker>, DateTime>(
  (ref, date) {
    final all = ref.watch(allWorkersProvider).valueOrNull ?? const [];
    final d = dateOnly(date);
    return all.where((w) => w.archived || !w.isEmployedOn(d)).toList();
  },
);

/// Progress plus the bulk action. This pair is the whole point of the screen:
/// fill everyone in at once, see immediately who is still blank.
class _MarkAllPanel extends ConsumerWidget {
  const _MarkAllPanel({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final progress = ref.watch(markProgressProvider(date));
    final dayStatus = ref.watch(dayStatusProvider(date));
    final bulk = ref.watch(bulkStatusProvider(date));
    final canMark = ref.watch(roleProvider).canMarkAttendance;
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(attendanceControllerProvider);

    Future<void> fill() async {
      try {
        final outcome = await controller.fillUnmarked(date);
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                outcome.didNothing
                    ? 'Everyone was already marked.'
                    : 'Marked ${outcome.filled.length} as '
                        '${bulk.label.toLowerCase()}'
                        '${outcome.skipped == 0 ? '.' : '. ${outcome.skipped} already marked were left as they were.'}',
              ),
              action: outcome.didNothing
                  ? null
                  : SnackBarAction(
                      label: 'Undo',
                      onPressed: () => controller.undoFill(outcome),
                    ),
            ),
          );
      } on StateError catch (e) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${progress.marked} / ${progress.total}',
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFamily: 'IBM Plex Mono',
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      TextSpan(
                        text: '  marked',
                        style: text.titleMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              if (progress.isComplete)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_rounded, size: 20, color: scheme.primary),
                    const SizedBox(width: 4),
                    Text(
                      'All done',
                      style: text.labelLarge?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                )
              else
                Text(
                  '${progress.pending} still blank',
                  maxLines: 1,
                  style: text.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 8,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 12),
          // Removed outright, not disabled, for a role that cannot mark
          // attendance at all - there is no "becomes enabled later" state
          // for this button to be waiting in.
          if (canMark)
            FilledButton.icon(
              onPressed:
                  dayStatus.canEdit && !progress.isComplete ? fill : null,
              icon: const Icon(Icons.done_all_rounded),
              label: Text(
                switch (bulk) {
                  _ when progress.isComplete => 'Everyone is marked',
                  _ => 'Mark all ${bulk.label.toLowerCase()}',
                },
              ),
            ),
          if (canMark && !progress.isComplete && dayStatus.canEdit)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Fills only the blank rows. Anyone you already marked stays '
                'as they are.',
                style:
                    text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// Read-only footer listing people who cannot be marked on this date, with
/// the reason. Showing them greyed out is kinder than making them vanish.
class _OffBooksSection extends StatelessWidget {
  const _OffBooksSection({required this.date, required this.workers});

  final DateTime date;
  final List<Worker> workers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = dateOnly(date);

    String reason(Worker w) {
      if (d.isBefore(dateOnly(w.joiningDate))) {
        return 'Joins ${Fmt.dayMedium.format(w.joiningDate)}';
      }
      if (w.exitDate case final DateTime exit) {
        return 'Left on ${Fmt.dayMedium.format(exit)}';
      }
      return 'Archived';
    }

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: Icon(Icons.person_off_outlined, color: scheme.onSurfaceVariant),
        title: Text(
          '${workers.length} not on the books on this date',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
        ),
        subtitle: Text(
          'Cannot be marked',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        children: [
          for (final w in workers)
            ListTile(
              leading: Opacity(opacity: 0.6, child: WorkerAvatar(worker: w, size: 38)),
              title: Text(w.name),
              subtitle: Text(reason(w)),
              trailing: const Icon(Icons.lock_outline, size: 18),
            ),
        ],
      ),
    );
  }
}
