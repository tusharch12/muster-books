// Walks the whole app on a phone-sized surface against the demo seed.
//
// Its real job is to fail on overflow: any RenderFlex overflow or layout
// assertion inside a screen is reported as a test exception, so this catches
// the class of bug that only shows up on a 390 x 844 handset.

import 'package:flutter/material.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/repositories/repositories.dart';
import 'package:flutter_app/src/ui/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// The root widget is `AuthGate`, which shows the login screen for a null
// session - every walk in this file overrides `sessionProvider` to an
// already signed-in admin so it reaches the five-tab shell these walks were
// written to exercise.
const _adminSession = Session(
  uid: 'owner-uid',
  bizId: 'biz-demo',
  role: Role.admin,
  displayName: 'Owner',
  email: 'owner@musterbooks.test',
);

List<Override> get _signedInAsAdmin => [
      sessionProvider.overrideWith((ref) => Stream.value(_adminSession)),
    ];

Future<void> _settle(WidgetTester tester) async {
  // Several providers chain a future onto a stream, so give the microtask
  // queue a handful of frames rather than relying on pumpAndSettle (which the
  // indeterminate progress indicators would keep awake forever).
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('every tab renders on a phone-sized screen', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(overrides: _signedInAsAdmin, child: const AttendanceApp()),
    );
    await _settle(tester);

    // Home - the landing tab
    expect(find.text('Home'), findsWidgets);
    expect(find.textContaining('marked'), findsWidgets);

    // Workers
    await tester.tap(find.text('Workers'));
    await _settle(tester);
    expect(find.text('Add worker'), findsOneWidget);
    expect(find.text('Ramesh Kumar'), findsWidgets);

    // Worker detail, which also renders a PayrollResult breakdown.
    await tester.tap(find.text('Ramesh Kumar').first);
    await _settle(tester);
    expect(find.text('Payable'), findsOneWidget);
    expect(find.text('Net payout'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Wage history'),
      find.byType(ListView).first,
      const Offset(0, -200),
    );
    await _settle(tester);
    expect(find.text('Wage history'), findsOneWidget);
    await tester.pageBack();
    await _settle(tester);

    // Register: the frozen-pane grid, plus a scroll in both directions.
    await tester.tap(find.text('Register'));
    await _settle(tester);
    expect(find.text('Worker'), findsOneWidget);
    expect(find.text('Worked'), findsOneWidget);
    await tester.drag(find.text('Worked'), const Offset(0, -120));
    await _settle(tester);
    await tester.fling(find.text('Worker'), const Offset(-200, 0), 600);
    await _settle(tester);

    // Ledger
    await tester.tap(find.text('Ledger'));
    await _settle(tester);
    expect(find.text('Suppliers'), findsOneWidget);
    await tester.tap(find.text('Suppliers'));
    await _settle(tester);
    expect(find.text('Total payable'), findsOneWidget);
    expect(find.text('Sharma Hardware'), findsOneWidget);
    await tester.tap(find.text('Sharma Hardware'));
    await _settle(tester);
    // The three-tab Bills/Deposits/Ledger container, not a bare statement -
    // see `PartyDetailScreen`.
    expect(find.text('Bills'), findsWidgets);
    expect(find.text('Deposits'), findsWidgets);
    expect(find.text('New bill'), findsOneWidget);
    await tester.tap(find.text('Ledger').last);
    await _settle(tester);
    expect(find.text('Bill received'), findsWidgets);
    await tester.pageBack();
    await _settle(tester);

    // Customers, and the receivables dashboard
    await tester.tap(find.text('Customers'));
    await _settle(tester);
    expect(find.text('Total receivable'), findsOneWidget);
    expect(find.text('Rao Construction'), findsOneWidget);
    await tester.tap(find.text('Rao Construction'));
    await _settle(tester);
    expect(find.text('Bills'), findsOneWidget);
    await tester.pageBack();
    await _settle(tester);

    // Settings
    await tester.tap(find.text('Settings'));
    await _settle(tester);
    expect(find.text('Weekly off'), findsOneWidget);

    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await _settle(tester);
    }
    expect(find.text('Sandwich rule'), findsOneWidget);
    await tester.tap(find.text('Sandwich rule'));
    await _settle(tester);

    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await _settle(tester);
    }
    expect(find.text('Holiday calendar'), findsOneWidget);
  });

  testWidgets('dark mode renders every tab too', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(overrides: _signedInAsAdmin, child: const AttendanceApp()),
    );
    await _settle(tester);

    expect(
      Theme.of(tester.element(find.text("Today's attendance"))).brightness,
      Brightness.dark,
    );

    for (final tab in ['Workers', 'Register', 'Ledger', 'Settings']) {
      await tester.tap(find.text(tab));
      await _settle(tester);
    }
    expect(find.text('Weekly off'), findsOneWidget);
  });
}
