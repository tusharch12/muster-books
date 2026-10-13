import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/ledger.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/date_grouping.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'ledger_entry_sheet.dart';
import 'void_dialog.dart';

/// Payment and credit-note entries on a customer/supplier account - the
/// "Deposits"/"Payments" tab (label per [LedgerVocabulary.paymentsSectionLabel])
/// inside `PartyDetailScreen`.
///
/// Deliberately filters [ledgerEntriesProvider] down to `payment`/`credit`
/// rather than opening its own repository stream - the Ledger tab right next
/// to this one already owns reading every entry for the party; duplicating
/// that stream would just be two sources of the same truth with extra steps.
class PaymentsTab extends ConsumerWidget {
  const PaymentsTab({
    required this.partyId,
    required this.partyType,
    super.key,
  });

  final String partyId;
  final LedgerPartyType partyType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entriesAsync = ref.watch(ledgerEntriesProvider(partyId));
    final vocab = ref.watch(ledgerVocabularyProvider(partyType));
    final symbol = ref.watch(currencySymbolProvider);
    final canCreate = ref.watch(roleProvider).canCreateBills;

    return Scaffold(
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              heroTag: 'fab-add-payment',
              onPressed: () => showLedgerEntrySheet(
                context,
                partyId: partyId,
                partyType: partyType,
                allowedTypes: const [
                  LedgerEntryType.payment,
                  LedgerEntryType.credit,
                ],
              ),
              icon: const Icon(Icons.add),
              label: Text('Add ${vocab.paymentsSectionLabel.toLowerCase()}'),
            )
          : null,
      body: switch (entriesAsync) {
        AsyncError(:final error) => ErrorState(
            message: 'Could not load payments.\n$error',
            onRetry: () => ref.invalidate(ledgerEntriesProvider(partyId)),
          ),
        AsyncLoading() when !entriesAsync.hasValue => const LoadingState(),
        _ => _PaymentsList(
            entries: (entriesAsync.valueOrNull ?? const <LedgerEntry>[])
                .where(
                  (e) =>
                      e.type == LedgerEntryType.payment ||
                      e.type == LedgerEntryType.credit,
                )
                .toList()
              ..sort((a, b) => b.date.compareTo(a.date)),
            vocab: vocab,
            partyType: partyType,
            symbol: symbol,
          ),
      },
    );
  }
}

class _PaymentsList extends StatelessWidget {
  const _PaymentsList({
    required this.entries,
    required this.vocab,
    required this.partyType,
    required this.symbol,
  });

  final List<LedgerEntry> entries;
  final LedgerVocabulary vocab;
  final LedgerPartyType partyType;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return EmptyState(
        icon: Icons.payments_outlined,
        title: 'Nothing recorded yet',
        message:
            '${vocab.paymentsSectionLabel} you record will show here.',
      );
    }
    // See `docs/ledger-ui-improvements.md` #3 and `groupByDate`'s doc
    // comment - [entries] is already sorted newest-first by the caller.
    final groups = groupByDate(entries, (e) => e.date);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
      children: [
        for (final group in groups) ...[
          DateGroupHeader(label: group.label),
          for (final entry in group.items)
            _PaymentTile(
              key: ValueKey(entry.id),
              entry: entry,
              partyType: partyType,
              symbol: symbol,
            ),
        ],
      ],
    );
  }
}

class _PaymentTile extends ConsumerWidget {
  const _PaymentTile({
    required this.entry,
    required this.partyType,
    required this.symbol,
    super.key,
  });

  final LedgerEntry entry;
  final LedgerPartyType partyType;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final canVoid = ref.watch(roleProvider).canVoidLedgerEntries && !entry.isVoided;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onLongPress: canVoid ? () => _confirmVoid(context, ref) : null,
        leading: CircleAvatar(
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          child: Icon(
            entry.type == LedgerEntryType.credit
                ? Icons.undo_outlined
                : Icons.payments_outlined,
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                entry.type.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (entry.paymentMode != null) ...[
              const SizedBox(width: 8),
              Chip(
                label: Text(entry.paymentMode!.label, style: const TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
            if (entry.isVoided) ...[
              const SizedBox(width: 8),
              const VoidedBadge(),
            ],
          ],
        ),
        subtitle: Text(
          entry.isVoided
              ? 'Voided: ${entry.voidReason ?? 'no reason recorded'}'
              : (entry.note ?? Fmt.dayMedium.format(entry.date)),
        ),
        trailing: Text(
          Fmt.money(entry.amount, symbol),
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            decoration: entry.isVoided ? TextDecoration.lineThrough : null,
            color: entry.isVoided ? scheme.onSurfaceVariant : null,
            fontFamily: 'IBM Plex Mono',
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmVoid(BuildContext context, WidgetRef ref) async {
    final reason = await promptVoidReason(
      context,
      title: 'Void this ${entry.type.label.toLowerCase()}?',
      body: '${Fmt.money(entry.amount, symbol)} on '
          '${Fmt.dayMedium.format(entry.date)} will stay in the history, '
          'marked voided, and stop counting toward the balance. This cannot '
          'be undone.',
    );
    if (reason == null) return;
    final by = ref.read(actorProvider);
    await ref
        .read(ledgerControllerProvider)
        .voidEntry(entry.partyId, entry.id, by: by, reason: reason);
  }
}
