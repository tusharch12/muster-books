import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/attendance_entry.dart';
import '../../models/business_settings.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'users_screen.dart';

/// Payroll policy. Every switch here changes money, so each one says what it
/// does in a sentence rather than assuming the owner knows the jargon.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(settingsStreamProvider);
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsControllerProvider);
    final resolver = ref.watch(cycleResolverProvider);
    final cycle = resolver.cycleFor(dateOnly(DateTime.now()));
    final canManageUsers = ref.watch(roleProvider).canManageUsers;

    if (async case AsyncError(:final error)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ErrorState(
          message: 'Could not load your settings.\n$error',
          onRetry: () => ref.invalidate(settingsStreamProvider),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        children: [
          if (canManageUsers) ...[
            SectionCard(
              title: 'Users',
              subtitle: 'Who may sign in, and what they may do',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.group_outlined),
                title: const Text('Manage users'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const UsersScreen()),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          SectionCard(
            title: 'Weekly off',
            subtitle: 'The rest day, or days, for the whole business',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var day = 1; day <= 7; day++)
                      FilterChip(
                        label: Text(Fmt.weekdayName(day).substring(0, 3)),
                        selected: settings.weeklyOffDays.contains(day),
                        onSelected: (on) {
                          final next = [...settings.weeklyOffDays];
                          if (on) {
                            next.add(day);
                          } else {
                            next.remove(day);
                          }
                          controller.update(
                            (s) => s.copyWith(weeklyOffDays: next..sort()),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                _Hint(
                  settings.weeklyOffDays.isEmpty
                      ? 'No weekly off is set, so "Mark all" will never '
                          'suggest a rest day.'
                      : 'On these days the Today screen offers Weekly off '
                          'instead of Present.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Payroll cycle',
            subtitle: 'Current cycle: ${Fmt.cycleRange(cycle)}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('1st to month end')),
                    ButtonSegment(value: 26, label: Text('26th to 25th')),
                  ],
                  selected: {settings.cycleStartDay == 26 ? 26 : 1},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => controller
                      .update((old) => old.copyWith(cycleStartDay: s.first)),
                ),
                const SizedBox(height: 8),
                _Hint(
                  settings.cycleStartDay == 26
                      ? 'A cycle runs the 26th of one month to the 25th of the '
                          'next, and is named after the month it ends in.'
                      : 'A cycle is a calendar month.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Monthly salary divisor',
            subtitle: 'How one day of a monthly salary is worked out',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RadioGroup<SalaryDivisor>(
                  groupValue: settings.salaryDivisor,
                  onChanged: (value) {
                    if (value != null) {
                      controller
                          .update((s) => s.copyWith(salaryDivisor: value));
                    }
                  },
                  child: Column(
                    children: [
                      for (final d in SalaryDivisor.values)
                        RadioListTile<SalaryDivisor>(
                          value: d,
                          contentPadding: EdgeInsets.zero,
                          title: Text(d.label),
                        ),
                    ],
                  ),
                ),
                _Hint(
                  'Example: a ${Fmt.money(18000, settings.currencySymbol)} '
                  'salary in this cycle works out at about '
                  '${Fmt.money(18000 / _divisorOf(settings, cycle), settings.currencySymbol)} '
                  'a day.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Overtime',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StepperRow(
                  label: 'Rate multiplier',
                  value: '${settings.otMultiplier.toStringAsFixed(2)} x',
                  onDown: settings.otMultiplier > 1
                      ? () => controller.update(
                            (s) => s.copyWith(
                              otMultiplier:
                                  (s.otMultiplier - 0.25).clamp(1.0, 4.0),
                            ),
                          )
                      : null,
                  onUp: settings.otMultiplier < 4
                      ? () => controller.update(
                            (s) => s.copyWith(
                              otMultiplier:
                                  (s.otMultiplier + 0.25).clamp(1.0, 4.0),
                            ),
                          )
                      : null,
                ),
                _Hint(
                  'Applied to the hourly rate worked out from the wage. '
                  'Overtime hours can be recorded on any status, including a '
                  'holiday.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Backdating',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StepperRow(
                  label: 'Days back the owner may still mark',
                  value: '${settings.allowBackdateDays}',
                  onDown: settings.allowBackdateDays > 0
                      ? () => controller.update(
                            (s) => s.copyWith(
                              allowBackdateDays: s.allowBackdateDays - 1,
                            ),
                          )
                      : null,
                  onUp: settings.allowBackdateDays < 60
                      ? () => controller.update(
                            (s) => s.copyWith(
                              allowBackdateDays: s.allowBackdateDays + 1,
                            ),
                          )
                      : null,
                ),
                _Hint(
                  settings.allowBackdateDays == 0
                      ? 'Only today can be marked. Forgotten days cannot be '
                          'fixed at all - most businesses want at least a few '
                          'days here.'
                      : 'Forgetting a day is normal. Quietly rewriting old '
                          'history is not, so every backdated change is logged.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Pay rules',
            child: Column(
              children: [
                SwitchListTile(
                  value: settings.sandwichRule,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sandwich rule'),
                  subtitle: const Text(
                    'Absent either side of a weekly off or holiday makes that '
                    'off-day unpaid too.',
                  ),
                  onChanged: (v) =>
                      controller.update((s) => s.copyWith(sandwichRule: v)),
                ),
                SwitchListTile(
                  value: settings.dailyWageWeeklyOffPaid,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pay daily workers for the weekly off'),
                  subtitle: const Text(
                    'Off by default: daily wage is paid per day worked.',
                  ),
                  onChanged: (v) => controller
                      .update((s) => s.copyWith(dailyWageWeeklyOffPaid: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const _HolidaySection(),
          const SizedBox(height: 20),
          Center(
            child: Text(
              'Currency: ${settings.currencySymbol}  -  amounts are shown in '
              'the Indian numbering system.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  /// Illustration only - the real divisor lives in the payroll calculator.
  /// Clamped at 1 so marking every weekday as a weekly off cannot divide by
  /// zero and print an infinity on screen.
  double _divisorOf(BusinessSettings settings, AttendanceCycle cycle) {
    final raw = switch (settings.salaryDivisor) {
      SalaryDivisor.calendar => cycle.dayCount.toDouble(),
      SalaryDivisor.fixed30 => 30.0,
      SalaryDivisor.fixed26 => 26.0,
      SalaryDivisor.workingDays =>
        cycle.days.where((d) => !settings.isWeeklyOff(d)).length.toDouble(),
    };
    return raw < 1 ? 1 : raw;
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.value,
    required this.onDown,
    required this.onUp,
  });

  final String label;
  final String value;
  final VoidCallback? onDown;
  final VoidCallback? onUp;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton.outlined(
          onPressed: onDown,
          icon: const Icon(Icons.remove),
          tooltip: 'Less',
        ),
        SizedBox(
          width: 62,
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFamily: 'IBM Plex Mono',
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ),
        IconButton.filledTonal(
          onPressed: onUp,
          icon: const Icon(Icons.add),
          tooltip: 'More',
        ),
      ],
    );
  }
}

class _HolidaySection extends ConsumerWidget {
  const _HolidaySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = dateOnly(DateTime.now());
    final range = (
      from: DateTime(now.year, 1, 1),
      to: DateTime(now.year + 1, 12, 31),
    );
    final holidaysAsync = ref.watch(holidaysProvider(range));
    final controller = ref.read(settingsControllerProvider);
    final scheme = Theme.of(context).colorScheme;

    Future<void> add() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: range.from,
        lastDate: range.to,
        helpText: 'Holiday date',
      );
      if (picked == null || !context.mounted) return;

      final name = await showDialog<String>(
        context: context,
        builder: (context) => _AddHolidayDialog(date: picked),
      );
      if (name == null) return;
      await controller.addHoliday(
        picked,
        name.isEmpty ? 'Holiday' : name,
      );
    }

    final holidays = holidaysAsync.valueOrNull ?? const <Holiday>[];

    return SectionCard(
      title: 'Holiday calendar',
      subtitle: 'Paid for monthly workers, unpaid for daily workers unless '
          'they work',
      trailing: IconButton.filledTonal(
        onPressed: add,
        icon: const Icon(Icons.add),
        tooltip: 'Add holiday',
      ),
      child: holidays.isEmpty
          ? _Hint(
              holidaysAsync.hasError
                  ? 'Could not load the holiday list. Pull down to try again.'
                  : 'No holidays added yet. Add Diwali, Holi, Independence '
                      'Day and anything else your workshop closes for.',
            )
          : Column(
              children: [
                for (final h in holidays)
                  ListTile(
                    key: ValueKey(h.id),
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.celebration_outlined,
                      color: scheme.primary,
                    ),
                    title: Text(h.name),
                    subtitle: Text(Fmt.dayFull.format(h.date)),
                    trailing: IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => controller.removeHoliday(h.date),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// The add-holiday dialog's content, as its own [StatefulWidget] so its
/// [TextEditingController] is disposed by the framework itself - only once
/// this subtree is actually removed from the tree, which is after the
/// dialog's exit transition finishes.
///
/// Disposing the controller manually right after `showDialog` resolves - the
/// shape this dialog used before - races that same transition: `showDialog`'s
/// future completes as soon as the route is popped, not once its
/// still-playing exit animation finishes, so a still-visible
/// `AnimatedBuilder` frame could rebuild this dialog's `TextField` against a
/// controller that was just disposed out from under it - a
/// "TextEditingController was used after being disposed" assertion severe
/// enough to crash the whole app, not just this dialog. See the identical fix
/// (and fuller explanation) on `_AddPartyDialog` in `ledger_accounts_screen.dart`.
class _AddHolidayDialog extends StatefulWidget {
  const _AddHolidayDialog({required this.date});

  final DateTime date;

  @override
  State<_AddHolidayDialog> createState() => _AddHolidayDialogState();
}

class _AddHolidayDialogState extends State<_AddHolidayDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Holiday on ${Fmt.dayMedium.format(widget.date)}'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'What is it called?',
          hintText: 'Diwali',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Add holiday'),
        ),
      ],
    );
  }
}
