import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/bill.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/date_grouping.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'bill_detail_screen.dart';
import 'create_bill_screen.dart';
import 'void_dialog.dart';

/// A party's bills, newest first, with a "New bill" FAB.
///
/// Wrapped in its own [Scaffold] with no [AppBar] of its own - `PartyDetailScreen`
/// already supplies one - purely so this tab can carry a FAB that differs
/// from the Payments tab's, with no `TabController` listening required in the
/// parent.
class BillsTab extends ConsumerWidget {
  const BillsTab({
    required this.partyId,
    required this.partyType,
    super.key,
  });

  final String partyId;
  final LedgerPartyType partyType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final billsAsync = ref.watch(billsProvider(partyId));
    final vocab = ref.watch(ledgerVocabularyProvider(partyType));
    final symbol = ref.watch(currencySymbolProvider);
    final canCreate = ref.watch(roleProvider).canCreateBills;

    return Scaffold(
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              heroTag: 'fab-new-bill',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CreateBillScreen(
                    partyId: partyId,
                    partyType: partyType,
                  ),
                ),
              ),
              icon: const Icon(Icons.post_add_outlined),
              label: const Text('New bill'),
            )
          : null,
      body: switch (billsAsync) {
        AsyncError(:final error) => ErrorState(
            message: 'Could not load bills.\n$error',
            onRetry: () => ref.invalidate(billsProvider(partyId)),
          ),
        AsyncLoading() when !billsAsync.hasValue => const LoadingState(),
        AsyncValue(:final value) when (value ?? const []).isEmpty => EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No bills yet',
            message: canCreate
                ? 'Raise the first ${vocab.billLabel.toLowerCase()} with the '
                    'button below.'
                : 'Bills raised on this account will show up here.',
          ),
        AsyncValue(:final value) => _GroupedBillsList(
            bills: value!,
            vocab: vocab,
            symbol: symbol,
          ),
      },
    );
  }
}

/// Bills grouped into Today/Yesterday/This week/etc. sections - see
/// `groupByDate`'s doc comment and `docs/ledger-ui-improvements.md` #3.
/// Re-sorts by [Bill.date] first: [billsProvider] orders by `billNumber`
/// descending, which agrees with date for almost every bill, but a
/// backdated bill (the date picker allows up to 3 years back) can have a
/// later `billNumber` than an earlier `date`, and grouping is a date
/// concept, not a numbering one.
class _GroupedBillsList extends StatelessWidget {
  const _GroupedBillsList({
    required this.bills,
    required this.vocab,
    required this.symbol,
  });

  final List<Bill> bills;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final sorted = [...bills]..sort((a, b) => b.date.compareTo(a.date));
    final groups = groupByDate(sorted, (b) => b.date);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
      children: [
        for (final group in groups) ...[
          DateGroupHeader(label: group.label),
          for (final bill in group.items)
            _BillTile(
              key: ValueKey(bill.id),
              bill: bill,
              vocab: vocab,
              symbol: symbol,
            ),
        ],
      ],
    );
  }
}

class _BillTile extends ConsumerWidget {
  const _BillTile({
    required this.bill,
    required this.vocab,
    required this.symbol,
    super.key,
  });

  final Bill bill;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BillDetailScreen(billId: bill.id),
          ),
        ),
        leading: CircleAvatar(
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          child: Text('#${bill.billNumber}', style: const TextStyle(fontSize: 11)),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                vocab.billLabel,
                style: const TextStyle(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (bill.isVoided) ...[
              const SizedBox(width: 8),
              const VoidedBadge(),
            ],
          ],
        ),
        subtitle: Text(
          [
            if (bill.externalReference case final ref? when ref.isNotEmpty)
              'Ref: $ref',
            bill.note ?? Fmt.dayMedium.format(bill.date),
          ].join(' · '),
        ),
        trailing: Text(
          Fmt.money(bill.total, symbol),
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            decoration: bill.isVoided ? TextDecoration.lineThrough : null,
            color: bill.isVoided ? scheme.onSurfaceVariant : null,
            fontFamily: 'IBM Plex Mono',
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
