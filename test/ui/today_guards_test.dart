// The rules that stop attendance being quietly falsified: no future dates, a
// warning when backdating, and read-only beyond the backdate window.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_harness.dart';

void main() {
  testWidgets('tomorrow cannot be reached from today', (tester) async {
    await pumpTodayScreen(tester);

    final forward = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.chevron_right),
    );
    expect(forward.onPressed, isNull);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('backdating one day warns but still allows marking',
      (tester) async {
    await pumpTodayScreen(tester);

    await tester.tap(find.byTooltip('Previous day'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.textContaining('You are editing a past date'), findsOneWidget);
    expect(find.text('Mark all present'), findsOneWidget);

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('beyond the backdate window the day is read-only',
      (tester) async {
    await pumpTodayScreen(tester);

    // The test seed allows 7 days back; walk 9 days into the past.
    for (var i = 0; i < 9; i++) {
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 20));

    expect(
      find.textContaining('Attendance can only be changed up to 7 days back'),
      findsOneWidget,
    );

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);

    // Tapping a row explains why instead of silently doing nothing.
    await tester.tap(find.text('Ramesh Kumar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
