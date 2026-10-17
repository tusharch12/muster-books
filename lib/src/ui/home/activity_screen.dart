import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/bill.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/date_grouping.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../ledger/bill_detail_screen.dart';

/// The full bill history behind Home's 5-item "Recent activity" strip -
/// every non-voided bill across every party, grouped by date the same way
/// `BillsTab`'s per-party list is. Home's strip stays capped at 5 by design
/// (a glance list that cannot grow unbounded); this screen is where "View
/// all" leads instead of growing that strip inline.
///
/// A generous fixed pull (200), not pagination - nothing else in this app
/// paginates yet (see `BillsTab`'s own flat per-party fetch and the Payments
/// tab), so this matches existing convention rather than introducing a new
/// gap.
class ActivityScreen extends ConsumerWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final billsAsync = ref.watch(recentBillsProvider(200));
    final symbol = ref.watch(currencySymbolProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Recent activity')),
      body: switch (billsAsync) {
        AsyncError(:final error) => ErrorState(
            message: 'Could not load bills.\n$error',
            onRetry: () => ref.invalidate(recentBillsProvider(200)),
          ),
        AsyncLoading() when !billsAsync.hasValue => const LoadingState(),
        AsyncValue(:final value) when (value ?? const []).isEmpty => const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No bills yet',
            message: 'Bills you raise or record will show up here.',
          ),
        AsyncValue(:final value) => _GroupedActivityList(
            bills: value!,
            symbol: symbol,
          ),
      },
    );
  }
}

/// Bills grouped into Today/Yesterday/This week/etc. sections, same helper
/// `BillsTab`'s `_GroupedBillsList` uses. Re-sorts by [Bill.date] first:
/// [recentBillsProvider] orders by `billNumber` descending, which agrees
/// with date for almost every bill, but a backdated bill (the date picker
/// allows up to 3 years back) can have a later `billNumber` than an earlier
/// `date`, and grouping is a date concept, not a numbering one - see
/// `BillsTab`'s own `_GroupedBillsList` doc comment for the same reasoning.
class _GroupedActivityList extends StatelessWidget {
  const _GroupedActivityList({required this.bills, required this.symbol});

  final List<Bill> bills;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final sorted = [...bills]..sort((a, b) => b.date.compareTo(a.date));
    final groups = groupByDate(sorted, (b) => b.date);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        for (final group in groups) ...[
          DateGroupHeader(label: group.label),
          for (final bill in group.items)
            _ActivityTile(key: ValueKey(bill.id), bill: bill, symbol: symbol),
        ],
      ],
    );
  }
}

/// One row in the full history - a merge of `BillsTab`'s `_BillTile` (the
/// card/avatar/bill-number shape) and Home's `_RecentBillRow` (the party
/// name and direction tag), since this list spans every party and needs to
/// say whose bill it is in a way a single-party list does not.
class _ActivityTile extends ConsumerWidget {
  const _ActivityTile({required this.bill, required this.symbol, super.key});

  final Bill bill;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same guard as `_RecentBillRow`, including the walk-in exception - see
    // its doc comment: a walk-in bill ([Bill.isWalkIn]) has no party by
    // design, and is displayed from [Bill.customerName] instead.
    final party =
        bill.partyId == null ? null : ref.watch(ledgerPartyProvider(bill.partyId!));
    if (!bill.isWalkIn && party == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isCustomer = bill.isWalkIn || party!.partyType == LedgerPartyType.customer;
    final name = bill.isWalkIn ? (bill.customerName ?? 'Walk-in') : party!.name;
    final tagColor = isCustomer ? scheme.primary : scheme.tertiary;
    final tag = isCustomer ? 'Billed' : 'Purchased';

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
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: tag,
                style: text.labelSmall?.copyWith(
                  color: tagColor,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'IBM Plex Mono',
                ),
              ),
              TextSpan(text: ' · ${Fmt.dayMedium.format(bill.date)}'),
            ],
          ),
        ),
        trailing: Text(
          Fmt.money(bill.total, symbol),
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFamily: 'IBM Plex Mono',
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
