import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/messaging/salary_slip_message.dart';
import 'package:flutter_app/src/models/payroll_result.dart';
import 'package:flutter_test/flutter_test.dart';

PayrollResult _result({
  double lopDays = 0,
  double otHours = 0,
  double otPay = 0,
  double advances = 0,
  double deductions = 0,
  WageType wageType = WageType.monthly,
}) =>
    PayrollResult(
      workerId: 'w1',
      cycleKey: '2026-10',
      wageType: wageType,
      counts: const {},
      otHours: otHours,
      eligibleDays: 30,
      perDay: 300,
      lopDays: lopDays,
      basePay: 8400 + lopDays * 300,
      otPay: otPay,
      advances: advances,
      deductions: deductions,
    );

void main() {
  group('buildSalarySlipMessage', () {
    test('matches the locked worked example (§3) field for field', () {
      final result = _result(
        lopDays: 2,
        otHours: 6,
        otPay: 450,
        advances: 2000,
        deductions: 200,
      );
      final msg = buildSalarySlipMessage(
        businessName: 'Sharma Hardware',
        workerName: 'Ramesh Kumar',
        cycleLabel: 'Oct 2026',
        asOf: DateTime(2026, 10, 17),
        result: result,
        isLocked: false,
      );
      expect(
        msg,
        'Hazri Khata — Sharma Hardware\n'
        'Ramesh Kumar — Payslip, Oct 2026 (as of 17 Oct 2026)\n'
        '\n'
        'Per day: ₹300\n'
        'Loss of pay (2 days): -₹600\n'
        'Base pay: ₹9,000\n'
        'Overtime (6 h): +₹450\n'
        'Gross: ₹9,450\n'
        'Advances taken: -₹2,000\n'
        'Fines/deductions: -₹200\n'
        'Net payout: ₹7,250\n'
        '\n'
        'This is the current calculation for this cycle — it may still '
        'change before the cycle closes.',
      );
    });

    test('loss of pay is hidden entirely when there are zero LOP days', () {
      final msg = buildSalarySlipMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        asOf: DateTime(2026, 10, 17),
        result: _result(),
        isLocked: false,
      );
      expect(msg, isNot(contains('Loss of pay')));
    });

    test('overtime is shown even at zero - matches _PayableCard\'s '
        'unconditional row, not a conditional one', () {
      final msg = buildSalarySlipMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        asOf: DateTime(2026, 10, 17),
        result: _result(wageType: WageType.daily),
        isLocked: false,
      );
      expect(msg, contains('Overtime (0 h): +₹0'));
    });

    test('a locked cycle states it has been paid', () {
      final msg = buildSalarySlipMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        asOf: DateTime(2026, 10, 17),
        result: _result(),
        isLocked: true,
      );
      expect(msg, endsWith('This has been paid for this cycle.'));
      expect(msg, isNot(contains('may still change')));
    });

    test('an unlocked cycle is never phrased as a completed payment', () {
      final msg = buildSalarySlipMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        asOf: DateTime(2026, 10, 17),
        result: _result(),
        isLocked: false,
      );
      expect(msg, isNot(contains('has been paid')));
      expect(msg, contains('may still change before the cycle closes'));
    });

    test('a per-day rate that genuinely carries paise keeps two decimals',
        () {
      final weird = PayrollResult(
        workerId: 'w1',
        cycleKey: '2026-10',
        wageType: WageType.monthly,
        counts: const {},
        otHours: 0,
        eligibleDays: 26,
        perDay: 323.08,
        lopDays: 0,
        basePay: 8400,
        otPay: 0,
        advances: 0,
        deductions: 0,
      );
      final msg = buildSalarySlipMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        asOf: DateTime(2026, 10, 17),
        result: weird,
        isLocked: false,
      );
      expect(msg, contains('Per day: ₹323.08'));
    });
  });
}
