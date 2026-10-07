import 'package:flutter_test/flutter_test.dart';

import 'today_harness.dart';

void main() {
  group('Today screen', () {
    testWidgets('starts with nobody marked and counts only markable workers',
        (tester) async {
      await pumpTodayScreen(tester);

      // Four workers exist, but one joins tomorrow, so the denominator is 3.
      expect(find.textContaining('0 / 3'), findsOneWidget);
      expect(find.text('3 still blank'), findsOneWidget);
      expect(find.text('1 not on the books on this date'), findsOneWidget);
    });

    testWidgets('an unmarked worker reads as Not marked, never as Absent',
        (tester) async {
      await pumpTodayScreen(tester);

      // Every markable row shows the neutral "not marked" state...
      expect(find.text('Not marked'), findsNWidgets(3));
      // ...and the "--" placeholder code, which is not a status code.
      expect(find.text('--'), findsNWidgets(3));
      // Nothing claims these people were absent.
      expect(find.text('Absent'), findsNothing);
      expect(find.text('A'), findsNothing);
    });

    testWidgets('Mark all present fills every blank row and updates the count',
        (tester) async {
      await pumpTodayScreen(tester);

      await tester.tap(find.text('Mark all present'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(find.textContaining('3 / 3'), findsOneWidget);
      expect(find.text('All done'), findsOneWidget);
      expect(find.text('Present'), findsNWidgets(3));
      expect(find.text('Not marked'), findsNothing);
    });

    testWidgets('marking one worker moves the counter by exactly one',
        (tester) async {
      await pumpTodayScreen(tester);

      await tester.tap(find.byTooltip('Mark present').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(find.textContaining('1 / 3'), findsOneWidget);
      expect(find.text('2 still blank'), findsOneWidget);
      expect(find.text('Present'), findsOneWidget);
      expect(find.text('Not marked'), findsNWidgets(2));
    });

    testWidgets('Mark all leaves an existing mark alone', (tester) async {
      final store = await pumpTodayScreen(tester);

      await tester.tap(find.byTooltip('Mark present').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      final firstMark = store.attendance.values.single;

      await tester.tap(find.text('Mark all present'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(store.attendance.length, 3);
      // The already-marked entry is the very same object: a bulk fill must
      // never rewrite a correction the owner already made.
      expect(store.attendance[firstMark.id], same(firstMark));
      expect(store.logs, isEmpty);
    });
  });
}
