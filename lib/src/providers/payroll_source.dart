import '../core/attendance_cycle.dart';
import '../models/payroll_result.dart';
import '../models/worker.dart';

/// The single seam between the UI and payroll arithmetic.
///
/// Screens only ever render a [PayrollResult]; they never calculate one. That
/// keeps the calculator out of the widget tree entirely.
///
/// `payrollSourceProvider` is wired to [RealPayrollSource], which drives the
/// tested `PayrollCalculator` from whichever repositories are in scope. The
/// seam remains useful for tests, which can override it with a stub rather
/// than assembling wage history and marks to reach one figure.
abstract interface class PayrollSource {
  /// The worker's outcome for [cycle]. Implementations must return a result
  /// whose `counts` only include days that were actually marked, so
  /// [PayrollResult.notMarkedDays] stays meaningful.
  Future<PayrollResult> compute({
    required Worker worker,
    required AttendanceCycle cycle,
  });
}
