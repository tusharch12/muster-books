import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../core/discount.dart';
import '../../core/enums.dart';
import '../../core/phone.dart';
import '../../messaging/bill_message.dart';
import '../../models/bill.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../common/whatsapp_launch.dart';
import 'bill_export.dart';
import 'create_bill_screen.dart';
import 'void_dialog.dart';

/// Same gap, same fallback as `lib/src/ui/muster/muster_screen.dart`'s
/// `_businessName` and `lib/src/ui/workers/worker_detail_screen.dart`'s - no
/// business-name field exists on `BusinessSettings` or `Session` today, so
/// this reuses the one literal already established rather than inventing a
/// second convention.
const _businessName = 'My Business';

/// One bill, in full: every line item (with its own discount, if it has
/// one), the bill-level discount, the GST that was actually calculated into
/// the total, the item-subtotal -> discount -> tax -> total breakdown behind
/// that total, and - admin only - the actions to edit or void it. Printing
/// is open to anyone who can already see this screen, in either direction,
/// voided or not - it is a read-only export of what is already on screen,
/// not a ledger-changing action (see [BillExport]'s doc comment).
class BillDetailScreen extends ConsumerWidget {
  const BillDetailScreen({required this.billId, super.key});

  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final billAsync = ref.watch(billProvider(billId));
    final symbol = ref.watch(currencySymbolProvider);
    final role = ref.watch(roleProvider);
    final bill = billAsync.valueOrNull;
    // Only a purchase bill (`LedgerPartyType.supplier`) gets an "Edit"
    // action - see the owner's own framing on this feature: it exists to
    // correct a typo on a bill THIS business recorded from someone else's
    // paper, not to amend a sales invoice already issued to a customer. A
    // walk-in bill has no `LedgerParty` at all, so it is never a purchase
    // bill either.
    final party = bill?.partyId == null
        ? null
        : ref.watch(ledgerPartyProvider(bill!.partyId!));
    final isPurchaseBill = party?.partyType == LedgerPartyType.supplier;
    // Same `isWalkIn` handling `_BillBody` already does, below, for the
    // same reason: a walk-in bill has no `LedgerParty` to read a name off.
    final billedToName = bill?.isWalkIn == true
        ? bill?.customerName
        : party?.name;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bill'),
        actions: [
          if (bill != null)
            IconButton(
              tooltip: 'Print this bill',
              icon: const Icon(Icons.print_outlined),
              onPressed: () => _printBill(context, bill, symbol, billedToName),
            ),
          if (bill != null &&
              isPurchaseBill &&
              role.canVoidLedgerEntries &&
              !bill.isVoided)
            IconButton(
              tooltip: 'Edit this bill',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CreateBillScreen(
                    partyId: bill.partyId,
                    partyType: LedgerPartyType.supplier,
                    editing: bill,
                  ),
                ),
              ),
            ),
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
      body:
          '${Fmt.money(bill.total, symbol)} will be removed from the '
          'balance, but the bill and this reason stay visible in history. '
          'This cannot be undone.',
    );
    if (reason == null) return;
    final by = ref.read(actorProvider);
    await ref
        .read(billControllerProvider)
        .voidBill(bill.id, by: by, reason: reason);
    ref.invalidate(billProvider(bill.id));
    if (bill.partyId != null) ref.invalidate(billsProvider(bill.partyId!));
  }

  /// Hands the PDF straight to the OS print/share sheet - the exact pattern
  /// `muster_screen.dart` already uses for its own "Print" tile, via the
  /// same `printing` package. No role gate: anyone who can already open
  /// this screen and read these figures can also print them (same "if you
  /// can view it, you can act on it" reasoning as the WhatsApp button
  /// below), and a voided bill prints fine too - it is just a document, not
  /// an action on the ledger (see [BillExport]'s doc comment for why that
  /// differs from WhatsApp, which does block a voided bill).
  Future<void> _printBill(
    BuildContext context,
    Bill bill,
    String symbol,
    String? billedToName,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Printing.layoutPdf(
        onLayout: (_) => BillExport.buildPdf(
          bill,
          businessName: _businessName,
          symbol: symbol,
          billedToName: billedToName,
        ),
        name: 'bill-${bill.billNumber}',
      );
    } catch (e) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text('Could not print this bill. $e')),
        );
    }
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
    final party = bill.partyId == null
        ? null
        : ref.watch(ledgerPartyProvider(bill.partyId!));
    final vocab = party == null
        ? null
        : ref.watch(ledgerVocabularyProvider(party.partyType));
    final billedTo = bill.isWalkIn ? bill.customerName : party?.name;

    // A walk-in bill is always a sale, so it reads with the customer
    // direction's label even though it has no `LedgerParty` to read a
    // `LedgerVocabulary` off of directly - see
    // docs/messaging-requirements.md §7.3.
    final directionLabel = bill.isWalkIn
        ? ref
              .watch(ledgerVocabularyProvider(LedgerPartyType.customer))
              .billLabel
        : (vocab?.billLabel ?? 'Bill');
    final phoneDigits = toWhatsAppNumber(
      bill.isWalkIn ? bill.customerPhone : party?.phone,
    );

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
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${billedTo ?? ''} - ${Fmt.dayFull.format(bill.date)}'
                    '${bill.isWalkIn ? ' (walk-in)' : ''}',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (bill.isWalkIn &&
                      bill.customerPhone != null &&
                      bill.customerPhone!.isNotEmpty)
                    Text(
                      bill.customerPhone!,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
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
            message:
                'Voided by ${bill.voidedBy ?? 'an admin'} on '
                '${bill.voidedAt == null ? '' : Fmt.dayMedium.format(bill.voidedAt!)}'
                ' - ${bill.voidReason ?? 'no reason recorded'}',
          ),
        ],
        // No new role gate - anyone who can already open this screen and
        // read these figures can also relay them onward (§7.2). Hidden
        // outright for a voided bill (§7.4): its own totals are no longer
        // what either side should be acting on.
        if (!bill.isVoided) ...[
          const SizedBox(height: 14),
          WhatsAppSendButton(
            label: 'Send via WhatsApp',
            icon: Icons.chat_outlined,
            disabledReason: phoneDigits == null ? missingPhoneReason : null,
            onSend: (context) => sendWhatsAppMessage(
              context,
              phoneDigits: phoneDigits!,
              text: buildBillMessage(
                businessName: _businessName,
                bill: bill,
                directionLabel: directionLabel,
                billedToName: billedTo ?? '',
              ),
            ),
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
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (line.discount != null)
                              Text(
                                'Discount: ${_discountLabel(line.discount!, symbol)} '
                                '(- ${Fmt.money(line.grossAmount - line.netAmount, symbol)})',
                                style: text.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (line.discount != null)
                            Text(
                              Fmt.money(line.grossAmount, symbol),
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                decoration: TextDecoration.lineThrough,
                                fontFamily: 'IBM Plex Mono',
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          Text(
                            Fmt.money(line.netAmount, symbol),
                            style: text.bodyLarge?.copyWith(
                              fontFamily: 'IBM Plex Mono',
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              const Divider(height: 20),
              SummaryRow(
                label: 'Item subtotal',
                value: Fmt.money(bill.itemSubtotal, symbol),
              ),
              if (bill.discount != null)
                SummaryRow(
                  label:
                      'Bill discount '
                      '(${_discountLabel(bill.discount!, symbol)})',
                  value:
                      '- ${Fmt.money(bill.discount!.amountOff(bill.itemSubtotal), symbol)}',
                  valueColor: scheme.error,
                ),
              if (bill.gstPercent != null)
                SummaryRow(
                  label: 'GST (${_fmtPercent(bill.gstPercent!)}%)',
                  value: '+ ${Fmt.money(bill.taxAmount, symbol)}',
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
        if (bill.externalReference != null &&
            bill.externalReference!.isNotEmpty) ...[
          const SizedBox(height: 14),
          SectionCard(
            title: "Supplier's bill number",
            subtitle: 'The number already printed on their invoice',
            child: SummaryRow(
              label: 'Reference',
              value: bill.externalReference!,
            ),
          ),
        ],
        if (bill.gstin != null) ...[
          const SizedBox(height: 14),
          SectionCard(
            title: 'GSTIN',
            subtitle: 'Reference only - not used in any calculation',
            child: SummaryRow(label: 'GSTIN', value: bill.gstin!),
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

/// `-500` for a flat discount, `-5%` for a percentage one - the same short
/// form used next to a line's or the bill's own discount, so the kind of
/// discount is legible at a glance rather than only its rupee effect.
String _discountLabel(Discount discount, String symbol) =>
    switch (discount.type) {
      DiscountType.flat => Fmt.money(discount.value, symbol),
      DiscountType.percent => '${_fmtPercent(discount.value)}%',
    };

/// `18` for a whole rate, `18.5` for a fractional one - no trailing zero.
String _fmtPercent(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);
