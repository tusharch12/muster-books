import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/payroll_result.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/payroll_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../common/worker_avatar.dart';
import '../ledger/ledger_screen.dart';
import '../theme/status_style.dart';
import 'wage_change_screen.dart';
import 'worker_form_screen.dart';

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
