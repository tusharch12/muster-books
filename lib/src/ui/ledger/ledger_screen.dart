import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/ledger.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/payroll_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'ledger_entry_sheet.dart';

/// A running statement for one ledger account.
///
/// Written against [LedgerPartyType] throughout: the supplier-accounts feature
/// opens this very screen with `partyType: LedgerPartyType.supplier` and every
/// label changes with it.
class LedgerScreen extends ConsumerWidget {
  const LedgerScreen({
    required this.partyId,
    required this.partyType,
    super.key,
  });

  final String partyId;
  final LedgerPartyType partyType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vocab = ref.watch(ledgerVocabularyProvider(partyType));
    final party = ref.watch(ledgerPartyProvider(partyId));
    final entriesAsync = ref.watch(ledgerEntriesProvider(partyId));
    final statement = ref.watch(statementProvider(partyId));
    final symbol = ref.watch(currencySymbolProvider);
    final role = ref.watch(roleProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(party?.name ?? vocab.partyNounCapital),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0),
          child: Container(height: 1, color: Theme.of(context).dividerColor),
        ),
      ),
      floatingActionButton: role.canRecordLedgerEntries
          ? FloatingActionButton.extended(
              heroTag: 'fab-add-ledger-entry',
              onPressed: () => showLedgerEntrySheet(
                context,
                partyId: partyId,
                partyType: partyType,
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add entry'),
            )
          : null,
      body: switch (entriesAsync) {
        AsyncError(:final error) => ErrorState(
            message: 'Could not load this account.\n$error',
            onRetry: () => ref.invalidate(ledgerEntriesProvider(partyId)),
          ),
        AsyncLoading() when !entriesAsync.hasValue => const LoadingState(),
        _ => Column(
            children: [
              _BalanceHeader(
                party: party,
                statement: statement,
                vocab: vocab,
                symbol: symbol,
              ),
              if (party?.linkedWorkerId != null)
                if (!role.canViewPayroll)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Text(
                      'Payout and salary are hidden for your role.',
                      style: TextStyle(fontStyle: FontStyle.italic),
                    ),
                  )
                else if (party?.linkedWorkerId case final String workerId)
                  _NetPayoutStrip(workerId: workerId, symbol: symbol),
              Expanded(
                child: statement.isEmpty
                    ? EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: vocab.entriesEmptyTitle,
                        message: vocab.entriesEmptyMessage,
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: statement.lines.length,
                        itemBuilder: (context, i) {
                          // Newest first: the owner checks the last thing
                          // that happened, not the first.
                          final line = statement
                              .lines[statement.lines.length - 1 - i];
                          return _StatementTile(
                            key: ValueKey(line.entry.id),
                            line: line,
                            vocab: vocab,
                            symbol: symbol,
                          );
                        },
                      ),
              ),
            ],
          ),
      },
    );
  }
}

class _BalanceHeader extends StatelessWidget {
  const _BalanceHeader({
    required this.party,
    required this.statement,
    required this.vocab,
    required this.symbol,
  });

  final LedgerParty? party;
  final Statement statement;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final balance = statement.closingBalance;
    final settled = balance.abs() < 0.5;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            vocab.balanceLabel(balance),
            style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Text(
            Fmt.money(balance.abs(), symbol),
            style: text.displaySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: settled
                  ? scheme.onSurface
                  : (balance > 0 ? scheme.error : scheme.primary),
              fontFamily: 'IBM Plex Mono',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MiniStat(
                label: 'Total out',
                value: Fmt.money(statement.totalDebits, symbol),
              ),
              const SizedBox(width: 18),
              _MiniStat(
                label: 'Total in',
                value: Fmt.money(statement.totalCredits, symbol),
              ),
              const SizedBox(width: 18),
              _MiniStat(label: 'Entries', value: '${statement.lines.length}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        Text(
          value,
          style: text.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            fontFamily: 'IBM Plex Mono',
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Gross minus advances minus deductions, for the cycle being viewed.
class _NetPayoutStrip extends ConsumerWidget {
  const _NetPayoutStrip({required this.workerId, required this.symbol});

  final String workerId;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cycleKey = ref.watch(selectedCycleKeyProvider);
    final payroll =
        ref.watch(payrollProvider((workerId: workerId, cycleKey: cycleKey)));
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    final result = payroll.valueOrNull;
    if (result == null) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Payout for ${Fmt.cycleLabel(cycleKey)}',
            style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${Fmt.money(result.grossPay, symbol)} gross'
                  '  -  ${Fmt.money(result.advances, symbol)} advances'
                  '  -  ${Fmt.money(result.deductions, symbol)} deductions',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFamily: 'IBM Plex Mono',
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                Fmt.money(result.netPay, symbol),
                style: text.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                  fontFamily: 'IBM Plex Mono',
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatementTile extends ConsumerWidget {
  const _StatementTile({
    required this.line,
    required this.vocab,
    required this.symbol,
    super.key,
  });

  final StatementLine line;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final entry = line.entry;
    final isDebit = entry.direction == LedgerDirection.debit;
    final amountColor = isDebit ? scheme.error : scheme.primary;
    final canRecord = ref.watch(roleProvider).canRecordLedgerEntries;

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ListTile(
        onLongPress: canRecord ? () => _confirmDelete(context, ref) : null,
        leading: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              Fmt.dayShort.format(entry.date),
              style: text.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              '${entry.date.year}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        title: Text(
          entry.type.label,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: entry.note == null ? null : Text(entry.note!),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${isDebit ? '+' : '-'} ${Fmt.money(entry.amount, symbol)}',
              style: text.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: amountColor,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              'bal ${Fmt.money(line.balanceAfter.abs(), symbol)}',
              style: text.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(
          '${line.entry.type.label} of '
          '${Fmt.money(line.entry.amount, symbol)} on '
          '${Fmt.dayMedium.format(line.entry.date)} will be removed and the '
          'balance recalculated.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(ledgerControllerProvider)
        .deleteEntry(line.entry.partyId, line.entry.id);
  }
}
