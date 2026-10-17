import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../core/phone.dart';
import '../../messaging/attendance_messages.dart';
import '../../messaging/salary_slip_message.dart';
import '../../models/attendance_entry.dart';
import '../../models/payroll_result.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import '../../providers/attendance_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/payroll_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../common/whatsapp_launch.dart';
import '../common/worker_avatar.dart';
import '../ledger/ledger_screen.dart';
import '../theme/status_style.dart';
import 'wage_change_screen.dart';
import 'worker_form_screen.dart';

/// No business-name field exists anywhere in `BusinessSettings` or `Session`
/// today - the same gap `lib/src/ui/muster/muster_screen.dart` already works
/// around with its own `_businessName = 'My Business'` constant. Matching
/// that exact fallback here rather than inventing a second convention; see
/// this feature's final report for the gap itself.
const _businessName = 'My Business';

class WorkerDetailScreen extends ConsumerWidget {
  const WorkerDetailScreen({required this.workerId, super.key});

  final String workerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final worker = ref.watch(workerProvider(workerId));
    final symbol = ref.watch(currencySymbolProvider);

    if (worker == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Worker')),
        body: const EmptyState(
          icon: Icons.person_search_outlined,
          title: 'Worker not found',
          message: 'This worker may have been removed on another device.',
        ),
      );
    }

    final cycleKey = ref.watch(selectedCycleKeyProvider);
    final cycle = ref.watch(cycleByKeyProvider(cycleKey));
    final payroll =
        ref.watch(payrollProvider((workerId: workerId, cycleKey: cycleKey)));
    final wages = ref.watch(wagesProvider(workerId));
    final currentWage = ref.watch(currentWageProvider(workerId));
    final role = ref.watch(roleProvider);
    final canManage = role.canManageWorkers;

    return Scaffold(
      appBar: AppBar(
        title: Text(worker.name),
        actions: [
          if (canManage) ...[
            IconButton(
              tooltip: 'Edit details',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => WorkerFormScreen(worker: worker),
                ),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (value) => switch (value) {
                'wage' => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WageChangeScreen(
                        worker: worker,
                        currentWage: currentWage,
                      ),
                    ),
                  ),
                'exit' => _confirmExit(context, ref, worker),
                'reinstate' => ref.read(workerControllerProvider).reinstate(worker),
                _ => null,
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'wage', child: Text('Change wage')),
                if (worker.archived)
                  const PopupMenuItem(
                    value: 'reinstate',
                    child: Text('Bring back to work'),
                  )
                else
                  const PopupMenuItem(
                    value: 'exit',
                    child: Text('Exit worker'),
                  ),
              ],
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        children: [
          _IdentityCard(
            worker: worker,
            wage: currentWage,
            symbol: symbol,
            showWage: role.canViewWages,
          ),
          // Today-scoped and cycle-independent, so it sits with identity, not
          // with the cycle picker below it - see docs/messaging-requirements.md
          // §2.1. Hidden, not disabled, when the role cannot mark attendance:
          // the same gate marking itself already uses.
          if (role.canMarkAttendance) ...[
            const SizedBox(height: 10),
            _SendTodayStatusButton(worker: worker),
          ],
          const SizedBox(height: 14),
          _CyclePicker(cycleKey: cycleKey),
          const SizedBox(height: 14),
          switch (payroll) {
            AsyncError(:final error) => ErrorState(
                message: 'Could not work out this cycle.\n$error',
                onRetry: () => ref.invalidate(
                  payrollProvider((workerId: workerId, cycleKey: cycleKey)),
                ),
              ),
            AsyncData(:final value) when value != null => Column(
                children: [
                  _CycleSummaryCard(result: value, cycle: cycle),
                  const SizedBox(height: 14),
                  if (role.canViewPayroll)
                    _PayableCard(result: value, symbol: symbol)
                  else
                    const _HiddenForRoleNotice(),
                  if (role.canMarkAttendance || role.canViewPayroll) ...[
                    const SizedBox(height: 14),
                    _MessagingCard(
                      worker: worker,
                      cycle: cycle,
                      cycleKey: cycleKey,
                      payroll: value,
                      canSendMonthlyAttendance: role.canMarkAttendance,
                      canSendSalarySlip: role.canViewPayroll,
                    ),
                  ],
                ],
              ),
            _ => const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: LoadingState(),
              ),
          },
          const SizedBox(height: 14),
          _LedgerCard(worker: worker, symbol: symbol),
          const SizedBox(height: 14),
          if (role.canViewWages)
            _WageHistoryCard(
              worker: worker,
              wages: wages,
              symbol: symbol,
              onChange: canManage
                  ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WageChangeScreen(
                            worker: worker,
                            currentWage: currentWage,
                          ),
                        ),
                      )
                  : null,
            ),
          const SizedBox(height: 20),
          if (canManage)
            if (!worker.archived)
              OutlinedButton.icon(
                onPressed: () => _confirmExit(context, ref, worker),
                icon: const Icon(Icons.logout),
                label: const Text('Exit worker'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              )
            else
              NoticeBanner(
                tone: NoticeTone.info,
                icon: Icons.archive_outlined,
                message: 'Archived on '
                    '${Fmt.dayMedium.format(worker.exitDate ?? worker.joiningDate)}. '
                    'All past attendance and payroll is kept.',
              ),
        ],
      ),
    );
  }

  Future<void> _confirmExit(
    BuildContext context,
    WidgetRef ref,
    Worker worker,
  ) async {
    final today = dateOnly(DateTime.now());
    var exitDate = today;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Exit ${worker.name}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'They stop appearing on the Today screen from the day after '
                'their last working day. Nothing is deleted - every past '
                'cycle, mark and advance stays exactly as it is.',
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Last working day'),
                subtitle: Text(Fmt.dayFull.format(exitDate)),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: exitDate,
                    firstDate: dateOnly(worker.joiningDate),
                    lastDate: today,
                  );
                  if (picked != null) {
                    setState(() => exitDate = dateOnly(picked));
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Exit worker'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await ref.read(workerControllerProvider).archive(worker.id, exitDate);
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.worker,
    required this.wage,
    required this.symbol,
    required this.showWage,
  });

  final Worker worker;
  final Wage? wage;
  final String symbol;
  final bool showWage;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            WorkerAvatar(worker: worker, size: 58),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    worker.name,
                    style: text.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    showWage
                        ? wageHint(worker, wage, symbol)
                        : 'Rate is hidden for your role',
                    style: text.bodyMedium?.copyWith(
                      fontFamily: 'IBM Plex Mono',
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (worker.code case final String code)
                        MetaChip(label: code, icon: Icons.badge_outlined),
                      if (worker.phone case final String phone)
                        MetaChip(label: phone, icon: Icons.call_outlined),
                      MetaChip(
                        label: 'Joined ${Fmt.dayShort.format(worker.joiningDate)}',
                        icon: Icons.event_available_outlined,
                      ),
                      if (worker.archived)
                        MetaChip(
                          label: 'Archived',
                          icon: Icons.archive_outlined,
                          color: scheme.error,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CyclePicker extends ConsumerWidget {
  const _CyclePicker({required this.cycleKey});

  final String cycleKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cycles = ref.watch(recentCyclesProvider);
    return InputDecorator(
      decoration: const InputDecoration(
        labelText: 'Payroll cycle',
        prefixIcon: Icon(Icons.date_range_outlined),
        filled: false,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: cycles.any((c) => c.key == cycleKey) ? cycleKey : null,
          isExpanded: true,
          items: [
            for (final c in cycles)
              DropdownMenuItem(
                value: c.key,
                child: Text('${Fmt.cycleLabel(c.key)}  -  ${Fmt.cycleRange(c)}'),
              ),
          ],
          onChanged: (value) {
            if (value != null) {
              ref.read(selectedCycleKeyProvider.notifier).set(value);
            }
          },
        ),
      ),
    );
  }
}

class _CycleSummaryCard extends StatelessWidget {
  const _CycleSummaryCard({required this.result, required this.cycle});

  final PayrollResult result;
  final AttendanceCycle cycle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statuses = AttendanceStatus.selectableFor(result.wageType)
        .where((s) => result.countOf(s) > 0)
        .toList();

    return SectionCard(
      title: 'This cycle',
      subtitle: Fmt.cycleRange(cycle),
      trailing: result.isLocked
          ? const MetaChip(label: 'Locked', icon: Icons.lock_outline)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (statuses.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Nothing marked in this cycle yet.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final s in statuses)
                  _CountTile(status: s, count: result.countOf(s)),
              ],
            ),
          const Divider(height: 22),
          SummaryRow(
            label: 'Days worked',
            value: Fmt.days(result.workedDays),
          ),
          SummaryRow(
            label: 'Overtime',
            value: Fmt.hours(result.otHours),
          ),
          SummaryRow(
            label: 'Days on the books',
            value: '${result.eligibleDays}',
          ),
          if (result.wageType == WageType.monthly)
            SummaryRow(
              label: 'Loss of pay',
              value: Fmt.days(result.lopDays),
            ),
          if (result.notMarkedDays > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: NoticeBanner(
                tone: NoticeTone.warning,
                icon: Icons.help_outline,
                message: '${result.notMarkedDays} '
                    '${result.notMarkedDays == 1 ? 'day has' : 'days have'} no '
                    'mark at all. They are not counted as absent and are not '
                    'deducted - fill them in to make the payout right.',
              ),
            ),
        ],
      ),
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({required this.status, required this.count});

  final AttendanceStatus status;
  final int count;

  @override
  Widget build(BuildContext context) {
    final style = StatusPalette.of(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: style.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: style.foreground,
              fontFamily: 'IBM Plex Mono',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${status.code} - ${status.label}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: style.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _PayableCard extends StatelessWidget {
  const _PayableCard({required this.result, required this.symbol});

  final PayrollResult result;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMonthly = result.wageType == WageType.monthly;

    return SectionCard(
      title: 'Payable',
      subtitle: isMonthly
          ? 'Salary less loss of pay'
          : 'Earned day by day',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SummaryRow(
            label: isMonthly ? 'Per day (salary / divisor)' : 'Wage per day',
            value: Fmt.moneyExact(result.perDay, symbol),
          ),
          if (isMonthly && result.lopDays > 0)
            SummaryRow(
              label: 'Loss of pay (${Fmt.days(result.lopDays)} days)',
              value: '- ${Fmt.money(result.perDay * result.lopDays, symbol)}',
              valueColor: scheme.error,
            ),
          SummaryRow(
            label: 'Base pay',
            value: Fmt.money(result.basePay, symbol),
          ),
          SummaryRow(
            label: 'Overtime (${Fmt.hours(result.otHours)})',
            value: Fmt.money(result.otPay, symbol),
          ),
          const Divider(height: 20),
          SummaryRow(
            label: 'Gross',
            value: Fmt.money(result.grossPay, symbol),
            emphasis: true,
          ),
          SummaryRow(
            label: 'Advances taken',
            value: '- ${Fmt.money(result.advances, symbol)}',
            valueColor: result.advances > 0 ? scheme.error : null,
          ),
          SummaryRow(
            label: 'Fines and deductions',
            value: '- ${Fmt.money(result.deductions, symbol)}',
            valueColor: result.deductions > 0 ? scheme.error : null,
          ),
          const Divider(height: 20),
          SummaryRow(
            label: 'Net payout',
            value: Fmt.money(result.netPay, symbol),
            emphasis: true,
            valueColor: scheme.primary,
          ),
        ],
      ),
    );
  }
}

class _LedgerCard extends ConsumerWidget {
  const _LedgerCard({required this.worker, required this.symbol});

  final Worker worker;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parties =
        ref.watch(ledgerPartiesProvider(LedgerPartyType.worker)).valueOrNull ??
            const [];
    final party = parties.where((p) => p.linkedWorkerId == worker.id).firstOrNull;
    final vocab = ref.watch(ledgerVocabularyProvider(LedgerPartyType.worker));

    return SectionCard(
      title: 'Advances and deductions',
      subtitle: party == null
          ? 'No account yet'
          : vocab.balanceLabel(party.balance),
      trailing: party == null
          ? null
          : TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LedgerScreen(
                    partyId: party.id,
                    partyType: LedgerPartyType.worker,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
      child: SummaryRow(
        label: 'Balance',
        value: Fmt.money((party?.balance ?? 0).abs(), symbol),
        emphasis: true,
      ),
    );
  }
}

class _WageHistoryCard extends StatelessWidget {
  const _WageHistoryCard({
    required this.worker,
    required this.wages,
    required this.symbol,
    required this.onChange,
  });

  final Worker worker;
  final AsyncValue<List<Wage>> wages;
  final String symbol;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final list = wages.valueOrNull ?? const <Wage>[];

    return SectionCard(
      title: 'Wage history',
      subtitle: 'Every rate is kept, oldest last',
      trailing: onChange == null
          ? null
          : TextButton(onPressed: onChange, child: const Text('Change')),
      child: list.isEmpty
          ? Text(
              'No rate on record yet.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            )
          : Column(
              children: [
                for (final w in list)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          w.effectiveTo == null
                              ? Icons.play_arrow_rounded
                              : Icons.history,
                          size: 18,
                          color: w.effectiveTo == null
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            w.effectiveTo == null
                                ? 'From ${Fmt.dayMedium.format(w.effectiveFrom)} - now'
                                : '${Fmt.dayMedium.format(w.effectiveFrom)} to '
                                    '${Fmt.dayMedium.format(w.effectiveTo!)}',
                            style: text.bodyMedium,
                          ),
                        ),
                        Text(
                          Fmt.money(w.amount, symbol),
                          style: text.bodyLarge?.copyWith(
                            fontWeight: w.effectiveTo == null
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: w.effectiveTo == null
                                ? null
                                : scheme.onSurfaceVariant,
                            fontFamily: 'IBM Plex Mono',
                            fontFeatures: const [FontFeature.tabularFigures()],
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

/// Stands in for [_PayableCard] when `role.canViewPayroll` is false - named
/// in a sentence, not just absent. The same wording the ledger screen uses
/// for the matching case, so a person who notices both never wonders if they
/// mean different things.
class _HiddenForRoleNotice extends StatelessWidget {
  const _HiddenForRoleNotice();

  @override
  Widget build(BuildContext context) {
    return const NoticeBanner(
      tone: NoticeTone.info,
      icon: Icons.visibility_off_outlined,
      message: 'Payout and salary are hidden for your role.',
    );
  }
}

/// "Send today's status" (`docs/messaging-requirements.md` §2.1) - reads
/// today's mark (or its absence) the same way the Today screen and muster
/// roll already do, and hands the rest to [buildDailyStatusMessage].
class _SendTodayStatusButton extends ConsumerWidget {
  const _SendTodayStatusButton({required this.worker});

  final Worker worker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = dateOnly(DateTime.now());
    final entry =
        ref.watch(entryForProvider((workerId: worker.id, date: today)));
    final phoneDigits = toWhatsAppNumber(worker.phone);

    return WhatsAppSendButton(
      label: "Send today's status",
      icon: Icons.today_outlined,
      disabledReason: phoneDigits == null ? missingPhoneReason : null,
      onSend: (context) => sendWhatsAppMessage(
        context,
        phoneDigits: phoneDigits!,
        text: buildDailyStatusMessage(
          workerName: worker.name,
          date: today,
          entry: entry,
        ),
      ),
    );
  }
}

/// "Send this month's attendance" and "Send salary slip"
/// (`docs/messaging-requirements.md` §2.2, §3) - grouped in one card because
/// both are scoped to whichever cycle `_CyclePicker` above has selected, the
/// same data `_CycleSummaryCard`/`_PayableCard` already show. Each button is
/// only built by the caller when its own role gate passes (see the `switch`
/// in [WorkerDetailScreen.build]), so this widget only has to decide what to
/// show when at least one of the two is true - never both false, which is
/// why it has no "hidden for your role" branch of its own.
class _MessagingCard extends ConsumerWidget {
  const _MessagingCard({
    required this.worker,
    required this.cycle,
    required this.cycleKey,
    required this.payroll,
    required this.canSendMonthlyAttendance,
    required this.canSendSalarySlip,
  });

  final Worker worker;
  final AttendanceCycle cycle;
  final String cycleKey;
  final PayrollResult payroll;
  final bool canSendMonthlyAttendance;
  final bool canSendSalarySlip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phoneDigits = toWhatsAppNumber(worker.phone);
    final disabledReason = phoneDigits == null ? missingPhoneReason : null;
    // The computed PayrollResult carries no lock state of its own - it is a
    // fresh calculation, not a read of what was actually paid - so the
    // "paid" wording in the slip must come from the same stream the Register
    // already locks a day's editing against, not from `payroll.isLocked`.
    final isLocked =
        ref.watch(cycleLockedProvider(cycleKey)).valueOrNull ?? false;

    return SectionCard(
      title: 'Send to worker',
      subtitle: 'Opens WhatsApp with the message ready to send',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (canSendMonthlyAttendance) ...[
            WhatsAppSendButton(
              label: "Send this month's attendance",
              icon: Icons.event_note_outlined,
              disabledReason: disabledReason,
              onSend: (context) => _sendMonthlyAttendance(
                context,
                ref,
                phoneDigits: phoneDigits!,
              ),
            ),
            if (canSendSalarySlip) const SizedBox(height: 10),
          ],
          if (canSendSalarySlip)
            WhatsAppSendButton(
              label: 'Send salary slip',
              icon: Icons.receipt_long_outlined,
              disabledReason: disabledReason,
              onSend: (context) => sendWhatsAppMessage(
                context,
                phoneDigits: phoneDigits!,
                text: buildSalarySlipMessage(
                  businessName: _businessName,
                  workerName: worker.name,
                  cycleLabel: Fmt.cycleLabel(cycleKey),
                  asOf: dateOnly(DateTime.now()),
                  result: payroll,
                  isLocked: isLocked,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Walks every calendar day from the cycle's start up to today or the
  /// cycle's own end, whichever is earlier (§2.2's locked default), filling
  /// in each day's [AttendanceEntry] or leaving it `null` for a gap -
  /// [buildMonthlyAttendanceMessage] does the grouping and wording, this just
  /// assembles the list it needs.
  Future<void> _sendMonthlyAttendance(
    BuildContext context,
    WidgetRef ref, {
    required String phoneDigits,
  }) async {
    List<AttendanceEntry> cycleEntries;
    try {
      cycleEntries = await ref.read(cycleEntriesProvider(cycleKey).future);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load this cycle.\n$error')),
        );
      }
      return;
    }

    final today = dateOnly(DateTime.now());
    final rangeEnd = cycle.end.isBefore(today) ? cycle.end : today;
    final byDate = {
      for (final e in cycleEntries)
        if (e.workerId == worker.id) e.dateKey: e,
    };
    final days = [
      for (final d in cycle.days)
        if (!d.isAfter(rangeEnd)) (d, byDate[dateKeyOf(d)]),
    ];

    final text = buildMonthlyAttendanceMessage(
      businessName: _businessName,
      workerName: worker.name,
      cycleLabel: Fmt.cycleLabel(cycleKey),
      cycleStart: cycle.start,
      rangeEnd: rangeEnd,
      days: days,
    );
    if (!context.mounted) return;
    await sendWhatsAppMessage(context, phoneDigits: phoneDigits, text: text);
  }
}
