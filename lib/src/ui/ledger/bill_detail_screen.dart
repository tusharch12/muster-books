import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/bill.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'void_dialog.dart';

/// One bill, in full: every line item, the discount, the GST reference card,
/// and - admin only - the action to void it.
class BillDetailScreen extends ConsumerWidget {
  const BillDetailScreen({required this.billId, super.key});

  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final billAsync = ref.watch(billProvider(billId));
    final symbol = ref.watch(currencySymbolProvider);
    final role = ref.watch(roleProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bill'),
        actions: [
          if (billAsync.valueOrNull case final Bill bill
              when role.canVoidLedgerEntries && !bill.isVoided)
            IconButton(
              tooltip: 'Void this bill',
              icon: const Icon(Icons.block_outlined),
              onPressed: () => _voidBill(context, ref, bill, symbol),
            ),
        ],
      ),
      body: switch (billAsync) {
        AsyncError(:final error) => ErrorState(
            message: 'Could not load this bill.\n$error',
            onRetry: () => ref.invalidate(billProvider(billId)),
          ),
        AsyncLoading() when !billAsync.hasValue => const LoadingState(),
        AsyncValue(:final value) when value == null => const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Bill not found',
            message: 'This bill may have been removed on another device.',
          ),
        AsyncValue(:final value) => _BillBody(bill: value!, symbol: symbol),
      },
    );
  }

  Future<void> _voidBill(
    BuildContext context,
    WidgetRef ref,
    Bill bill,
    String symbol,
  ) async {
    final reason = await promptVoidReason(
      context,
      title: 'Void bill #${bill.billNumber}?',
      body: '${Fmt.money(bill.total, symbol)} will be removed from the '
          'balance, but the bill and this reason stay visible in history. '
          'This cannot be undone.',
    );
    if (reason == null) return;
    final by = ref.read(actorProvider);
    await ref
        .read(billControllerProvider)
        .voidBill(bill.id, by: by, reason: reason);
    ref.invalidate(billProvider(bill.id));
    ref.invalidate(billsProvider(bill.partyId));
  }
}

class _BillBody extends ConsumerWidget {
  const _BillBody({required this.bill, required this.symbol});

  final Bill bill;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final party = ref.watch(ledgerPartyProvider(bill.partyId));
    final vocab = party == null
        ? null
        : ref.watch(ledgerVocabularyProvider(party.partyType));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${vocab?.billLabel ?? 'Bill'} #${bill.billNumber}',
                    style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${party?.name ?? ''} - ${Fmt.dayFull.format(bill.date)}',
                    style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (bill.isVoided) const VoidedBadge(),
          ],
        ),
        if (bill.isVoided) ...[
          const SizedBox(height: 10),
          NoticeBanner(
            tone: NoticeTone.danger,
            icon: Icons.block_outlined,
            message: 'Voided by ${bill.voidedBy ?? 'an admin'} on '
                '${bill.voidedAt == null ? '' : Fmt.dayMedium.format(bill.voidedAt!)}'
                ' - ${bill.voidReason ?? 'no reason recorded'}',
          ),
        ],
        const SizedBox(height: 16),
        SectionCard(
          title: 'Line items',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in bill.lineItems)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.description),
                            Text(
                              '${Fmt.days(line.quantity)} x '
                              '${Fmt.moneyExact(line.rate, symbol)}',
                              style: text.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        Fmt.money(line.amount, symbol),
                        style: text.bodyLarge?.copyWith(
                          fontFamily: 'IBM Plex Mono',
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 20),
              SummaryRow(label: 'Subtotal', value: Fmt.money(bill.subtotal, symbol)),
              if (bill.discount != null && bill.discount! > 0)
                SummaryRow(
                  label: 'Discount',
                  value: '- ${Fmt.money(bill.discount!, symbol)}',
                  valueColor: scheme.error,
                ),
              const Divider(height: 20),
              SummaryRow(
                label: 'Total',
                value: Fmt.money(bill.total, symbol),
                emphasis: true,
              ),
            ],
          ),
        ),
        if (bill.gstin != null || bill.taxAmount != null) ...[
          const SizedBox(height: 14),
          SectionCard(
            title: 'GST reference',
            subtitle: 'Reference only - not included in the total above',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (bill.gstin != null)
                  SummaryRow(label: 'GSTIN', value: bill.gstin!),
                if (bill.taxAmount != null)
                  SummaryRow(
                    label: 'Tax amount',
                    value: Fmt.money(bill.taxAmount!, symbol),
                  ),
              ],
            ),
          ),
        ],
        if (bill.note != null && bill.note!.isNotEmpty) ...[
          const SizedBox(height: 14),
          SectionCard(title: 'Note', child: Text(bill.note!)),
        ],
        const SizedBox(height: 14),
        Text(
          'Posted by ${bill.createdBy ?? 'unknown'}'
          '${bill.createdAt == null ? '' : ' on ${Fmt.dayFull.format(bill.createdAt!)}'}',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
