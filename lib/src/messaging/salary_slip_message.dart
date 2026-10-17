import '../models/payroll_result.dart';
import 'message_formatting.dart';

/// The text for an on-demand salary slip (`docs/messaging-requirements.md`
/// §3) - every figure read off [result] verbatim, in the same order and
/// under the same conditional visibility as `_PayableCard`
/// (`lib/src/ui/workers/worker_detail_screen.dart`), because acceptance
/// criterion 14 requires parity with that card, not with this section's own
/// prose summary of it.
///
/// Two lines are conditional, and only one of them the way the prose might
/// suggest - this was checked against `_PayableCard`'s actual source, not
/// assumed from the doc:
///
///  * **Loss of pay** - shown only when [PayrollResult.lopDays] is greater
///    than zero, exactly `_PayableCard`'s `if (isMonthly && result.lopDays >
///    0)` guard. (`lopDays` is always `0` for a daily worker by construction
///    - see [PayrollResult.lopDays]'s own doc comment - so checking it alone
///    is equivalent to checking both.)
///  * **Overtime** - `_PayableCard` shows this row unconditionally, even
///    when [PayrollResult.otPay] and `otHours` are both zero. This function
///    matches that exactly, which is a deliberate deviation from this
///    feature's own task brief (which described the overtime row as
///    conditional on `otPay > 0`) in favour of the actual card it is
///    required to stay in parity with.
///
/// "Advances taken" and "Fines/deductions" are likewise unconditional on
/// `_PayableCard` - only their colour is conditional, which has no plain-text
/// equivalent - so both always appear here too, even at zero.
///
/// Sign prefixes (`-` on a deduction, `+` on overtime/an addition) are this
/// function's own addition, not present on `_PayableCard` itself: the card
/// conveys direction with colour, which a plain WhatsApp message has no
/// equivalent for, so a prefix carries the same information in text - this
/// matches `docs/messaging-requirements.md` §3's own worked example exactly.
String buildSalarySlipMessage({
  required String businessName,
  required String workerName,
  required String cycleLabel,
  required DateTime asOf,
  required PayrollResult result,
  required bool isLocked,
}) {
  final lines = <String>[
    'Hazri Khata — $businessName',
    '$workerName — Payslip, $cycleLabel (as of ${MsgFmt.dayFull(asOf)})',
    '',
    'Per day: ${MsgFmt.moneyExact(result.perDay)}',
    if (result.lopDays > 0)
      'Loss of pay (${MsgFmt.days(result.lopDays)} days): '
          '-${MsgFmt.money(result.perDay * result.lopDays)}',
    'Base pay: ${MsgFmt.money(result.basePay)}',
    'Overtime (${MsgFmt.hours(result.otHours)}): +${MsgFmt.money(result.otPay)}',
    'Gross: ${MsgFmt.money(result.grossPay)}',
    'Advances taken: -${MsgFmt.money(result.advances)}',
    'Fines/deductions: -${MsgFmt.money(result.deductions)}',
    'Net payout: ${MsgFmt.money(result.netPay)}',
    '',
    isLocked
        ? 'This has been paid for this cycle.'
        : 'This is the current calculation for this cycle — it may still '
            'change before the cycle closes.',
  ];
  return lines.join('\n');
}
