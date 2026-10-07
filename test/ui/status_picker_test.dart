// The quick status picker: two taps to any status, overtime on any status, and
// clearing a mark returns the day to "not marked" rather than to Absent.

import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_harness.dart';

Future<void> _tick(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('picking Half day from the sheet marks the worker',
      (tester) async {
    final store = await pumpTodayScreen(tester);

    await tester.tap(find.text('Ramesh Kumar'));
    await _tick(tester);

    // Monthly workers are not offered Double shift.
    expect(find.text('Half day'), findsOneWidget);
    expect(find.text('Double shift'), findsNothing);

    await tester.tap(find.text('Half day'));
    await _tick(tester);

    expect(store.attendance.values.single.status, AttendanceStatus.halfDay);
    expect(find.textContaining('1 / 3'), findsOneWidget);
  });

  testWidgets('a daily-wage worker is offered Double shift', (tester) async {
    await pumpTodayScreen(tester);

    await tester.tap(find.text('Suresh Yadav'));
    await _tick(tester);

    expect(find.text('Double shift'), findsOneWidget);
  });

  testWidgets('overtime needs a status first, then applies to it',
      (tester) async {
    final store = await pumpTodayScreen(tester);

    await tester.tap(find.text('Ramesh Kumar'));
    await _tick(tester);
    expect(find.text('Pick a status first, then add overtime.'), findsOneWidget);

    await tester.tap(find.text('Holiday'));
    await _tick(tester);

    // Re-open and add overtime on top of a holiday.
    await tester.tap(find.text('Ramesh Kumar'));
    await _tick(tester);
    expect(
      find.text('Can be added on any status, even a holiday.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('More overtime'));
    await _tick(tester);

    final entry = store.attendance.values.single;
    expect(entry.status, AttendanceStatus.holiday);
    expect(entry.otHours, 0.5);
  });

  testWidgets('clearing a mark returns the day to not marked', (tester) async {
    final store = await pumpTodayScreen(tester);

    // Rows are in alphabetical order, so reach the worker by name rather
    // than by position.
    await tester.tap(find.text('Ramesh Kumar'));
    await _tick(tester);
    await tester.tap(find.text('Present'));
    await _tick(tester);
    expect(store.attendance, hasLength(1));

    await tester.tap(find.text('Ramesh Kumar'));
    await _tick(tester);
    await tester.tap(find.text('Clear mark'));
    await _tick(tester);

    expect(store.attendance, isEmpty);
    expect(find.textContaining('0 / 3'), findsOneWidget);
    expect(find.text('Not marked'), findsNWidgets(3));
    expect(find.text('Absent'), findsNothing);
  });
}
