import '../core/attendance_cycle.dart';
import '../models/payroll_result.dart';
import '../models/worker.dart';

/// The single seam between the UI and payroll arithmetic.
///
/// Screens only ever render a [PayrollResult]; they never calculate one. That
/// keeps the real calculator (`lib/src/payroll/`) out of the widget tree, and
/// means wiring it up later is one provider override:
///
/// ```dart
/// ProviderScope(
///   overrides: [payrollSourceProvider.overrideWithValue(RealPayrollSource(...))],
///   child: AttendanceApp(),
/// )
/// ```
abstract interface class PayrollSource {
  /// The worker's outcome for [cycle]. Implementations must return a result
  /// whose `counts` only include days that were actually marked, so
  /// [PayrollResult.notMarkedDays] stays meaningful.
  Future<PayrollResult> compute({
    required Worker worker,
    required AttendanceCycle cycle,
  });
}
