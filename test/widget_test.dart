// Smoke test: the whole app boots against the in-memory fakes, with no
// Firebase and no network, and lands on the Home screen once signed in.
//
// The root widget is now `AuthGate`, which shows the login screen for a null
// session - this is why `sessionProvider` is overridden to an already
// signed-in admin here. A fresh, unauthenticated boot is covered separately
// by the login-screen tests.

import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/repositories/repositories.dart';
import 'package:flutter_app/src/ui/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _adminSession = Session(
  uid: 'owner-uid',
  bizId: 'biz-demo',
  role: Role.admin,
  displayName: 'Owner',
  email: 'owner@musterbooks.test',
);

void main() {
  testWidgets('App boots to the Home screen with the five tabs',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith((ref) => Stream.value(_adminSession)),
        ],
        child: const AttendanceApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text("Today's attendance"), findsOneWidget);
    for (final tab in ['Home', 'Workers', 'Register', 'Ledger', 'Settings']) {
      expect(find.text(tab), findsWidgets, reason: 'missing $tab tab');
    }
  });
}
