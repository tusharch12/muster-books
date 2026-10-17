import '../core/discount.dart';
import '../core/enums.dart';
import '../models/bill.dart';
import '../models/bill_line_item.dart';
import 'message_formatting.dart';

/// The text for "Send via WhatsApp" on a bill (`docs/messaging-requirements.md`
/// §7.3). A pure formatter over [bill] plus the two strings a caller has
/// already resolved elsewhere:
///
///  * [directionLabel] - `LedgerVocabulary.billLabel` for the bill's party
///    ("Sales bill" for a customer, "Bill received" for a supplier). This
///    function deliberately does not resolve a [LedgerParty] or know about
///    `LedgerVocabulary` itself - that lookup belongs to whoever already has
///    the party loaded (the UI/provider layer), not to a text formatter.
///  * [billedToName] - `bill.customerName` for a walk-in bill, the party's
///    name otherwise - exactly what `_BillBody.billedTo` already computes on
///    `BillDetailScreen`, reused rather than recomputed here.
///
/// Every total figure - [Bill.itemSubtotal], [Bill.discount]'s amount off,
/// [Bill.taxAmount]/[Bill.gstPercent] and [Bill.total] - is read straight off
/// [bill], in the same order `bill_detail_screen.dart`'s `_BillBody` renders
/// them, never recomputed independently (acceptance criterion 20).
///
/// **Whether a voided bill may be shared at all is NOT this function's
/// decision.** §7.4 locks that to "no, hide the action" - but that is a
/// visibility rule for a button, which belongs in the UI layer that owns the
/// button, not a guard inside a pure text formatter that has no business
/// refusing to format a `Bill` it is handed. This function will format a
/// voided bill's text exactly like any other if asked to; the caller is the
/// one that must never ask, per acceptance criterion 19.
///
/// **Line-item text is this function's own call, not a literal reproduction
/// of §7.3's worked example.** That example's own numbers do not reconcile
/// internally (a "5%" line discount shown against a figure that is not 5%
/// of the line total it is attached to), so it is read as illustrating the
/// message's *shape* - a header, numbered lines with an optional discount
/// sub-line, then the subtotal/discount/GST/total block, then a closing
/// line - rather than as a byte-exact oracle for the line-item row. Each
/// line renders as `{n}. {description} x {rate} = {amount}`, where `rate`
/// uses the same conditional-paise formatting `_BillBody` uses for a line's
/// rate, and `amount` is [BillLineItem.netAmount] - the figure actually
/// owed for that line after its own discount, which is what a recipient
/// checking the bill against what they bought actually needs to see.
String buildBillMessage({
  required String businessName,
  required Bill bill,
  required String directionLabel,
  required String billedToName,
}) {
  final lines = <String>[
    'Hazri Khata — $businessName',
    '$directionLabel #${bill.billNumber} — $billedToName',
    MsgFmt.dayFull(bill.date),
    '',
  ];

  for (var i = 0; i < bill.lineItems.length; i++) {
    final line = bill.lineItems[i];
    lines.add(
      '${i + 1}. ${line.description} x ${MsgFmt.moneyExact(line.rate)} '
      '= ${MsgFmt.money(line.netAmount)}',
    );
    if (line.discount != null) {
      lines.add(
        '   Discount: ${_negativeDiscountLabel(line.discount!)} '
        '(-${MsgFmt.money(line.grossAmount - line.netAmount)})',
      );
    }
  }

  lines.addAll([
    '',
    'Item subtotal: ${MsgFmt.money(bill.itemSubtotal)}',
    if (bill.discount != null)
      'Bill discount (${_negativeDiscountLabel(bill.discount!)}): '
          '-${MsgFmt.money(bill.discount!.amountOff(bill.itemSubtotal))}',
    if (bill.gstPercent != null)
      'GST (${MsgFmt.percent(bill.gstPercent!)}%): +${MsgFmt.money(bill.taxAmount)}',
    'Total: ${MsgFmt.money(bill.total)}',
    '',
    'Thank you for your business!',
  ]);

  return lines.join('\n');
}

/// `-₹500` for a flat discount, `-5%` for a percentage one - the same short
/// form `bill_detail_screen.dart`'s private `_discountLabel` uses, with an
/// explicit leading `-` added. The screen leaves the minus sign to colour
/// (`scheme.error`) and a separately-prefixed value; plain text has no
/// colour, so the sign is folded into this label instead, matching
/// `docs/messaging-requirements.md` §7.3's own worked example (`-5%`,
/// `-₹500`) rather than the screen's unsigned `(5%)`/`(₹500)`.
String _negativeDiscountLabel(Discount discount) => switch (discount.type) {
      DiscountType.flat => '-${MsgFmt.money(discount.value)}',
      DiscountType.percent => '-${MsgFmt.percent(discount.value)}%',
    };
