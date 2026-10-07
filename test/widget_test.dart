// Smoke test: the whole app boots against the in-memory fakes, with no
// Firebase and no network, and lands on the Today screen.

import 'package:flutter_app/src/ui/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('App boots to the Today screen with the five tabs',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: AttendanceApp()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('Attendance'), findsOneWidget);
    for (final tab in ['Today', 'Workers', 'Register', 'Ledger', 'Settings']) {
      expect(find.text(tab), findsWidgets, reason: 'missing $tab tab');
    }
  });
}
