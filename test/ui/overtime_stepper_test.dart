import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_harness.dart';

/// Overtime is common in this business, so it was moved out of the status
/// sheet and onto the Today row. These tests pin the two rules that make that
/// safe: it never appears on an unmarked day, and it never invents a status.
void main() {
  /// The one-tap "they turned up" button. On a seed with no weekly off and no
  /// holidays the bulk status is always Present.
  Future<void> markFirstWorker(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Mark present').first);
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> addAnHour(WidgetTester tester) async {
    await tester.tap(find.byTooltip('One hour more overtime').first);
    await tester.pump(const Duration(milliseconds: 20));
  }

  testWidgets('an unmarked day shows no overtime control at all',
      (tester) async {
    await pumpTodayScreen(tester);

    expect(
      find.textContaining('OT'),
      findsNothing,
      reason: 'overtime cannot exist without a status, and 25 dead steppers '
          'on an unmarked morning would be noise',
    );
    expect(find.byTooltip('One hour more overtime'), findsNothing);
  });

  testWidgets('marking a day reveals the stepper, starting at zero',
      (tester) async {
    await pumpTodayScreen(tester);
    await markFirstWorker(tester);

    expect(find.text('OT'), findsOneWidget);
    expect(find.byTooltip('One hour more overtime'), findsOneWidget);
  });

  testWidgets('each tap adds one whole hour', (tester) async {
    final store = await pumpTodayScreen(tester);
    await markFirstWorker(tester);

    await addAnHour(tester);
    expect(find.text('OT 1h'), findsOneWidget);

    await addAnHour(tester);
    await addAnHour(tester);
    expect(find.text('OT 3h'), findsOneWidget);

    final cycleKey =
        const CycleResolver().cycleKeyFor(dateOnly(DateTime.now()));
    final marked = store
        .entriesForCycle(cycleKey)
        .where((e) => e.otHours > 0)
        .toList();
    expect(marked, hasLength(1));
    expect(marked.single.otHours, 3);
  });

  testWidgets('overtime never changes the status it was recorded against',
      (tester) async {
    final store = await pumpTodayScreen(tester);
    await markFirstWorker(tester);
    await addAnHour(tester);

    final cycleKey =
        const CycleResolver().cycleKeyFor(dateOnly(DateTime.now()));
    final entry = store
        .entriesForCycle(cycleKey)
        .firstWhere((e) => e.otHours > 0);
    expect(entry.status, AttendanceStatus.present);
  });

  testWidgets('the minus button is dead at zero and live above it',
      (tester) async {
    await pumpTodayScreen(tester);
    await markFirstWorker(tester);

    // At zero there is nothing to take away, so the control must not offer a
    // tap that would do nothing.
    expect(find.text('OT'), findsOneWidget);
    await tester.tap(find.byTooltip('One hour less overtime').first);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('OT'), findsOneWidget);

    await addAnHour(tester);
    expect(find.text('OT 1h'), findsOneWidget);

    await tester.tap(find.byTooltip('One hour less overtime').first);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('OT'), findsOneWidget);
    expect(find.text('OT 1h'), findsNothing);
  });
}
