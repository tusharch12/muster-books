// Proves the three things the role-gating pass is actually for:
//
//  * a normal user cannot see a wage rate or a payroll figure anywhere
//    (Today screen, worker detail, ledger screen);
//  * the bottom navigation differs by role - tabs are removed, not
//    disabled;
//  * (the last-admin guard itself is covered end-to-end in
//    `fake_user_repository_test.dart`, since it is a repository-level rule,
//    not a widget one).

import 'package:flutter/material.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/repositories/repositories.dart';
import 'package:flutter_app/src/ui/ledger/ledger_screen.dart';
import 'package:flutter_app/src/ui/shell/app_shell.dart';
import 'package:flutter_app/src/ui/theme/app_theme.dart';
import 'package:flutter_app/src/ui/workers/worker_detail_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_harness.dart';

const _admin = Session(
  uid: 'owner-uid',
  bizId: 'biz-demo',
  role: Role.admin,
  displayName: 'Owner',
);

const _normalUser = Session(
  uid: 'user-uid',
  bizId: 'biz-demo',
  role: Role.user,
  displayName: 'Site Supervisor',
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('Today screen hides money from a normal user', () {
    testWidgets('admin sees the wage rate and the bulk mark button',
        (tester) async {
      await pumpTodayScreen(
        tester,
        overrides: [
          sessionProvider.overrideWith((ref) => Stream.value(_admin)),
        ],
      );

      expect(find.textContaining('a month'), findsWidgets);
      expect(find.textContaining('Mark all'), findsOneWidget);
    });

    testWidgets(
        'normal user sees neither the wage rate nor the bulk mark button',
        (tester) async {
      await pumpTodayScreen(
        tester,
        overrides: [
          sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
        ],
      );

      expect(find.textContaining('a month'), findsNothing);
      expect(find.textContaining('Mark all'), findsNothing);
      expect(
        find.text(
          'You can view attendance but cannot mark it. Ask an admin to '
          'make changes.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Worker detail screen hides payroll from a normal user', () {
    testWidgets('admin sees the payable breakdown and the net payout',
        (tester) async {
      final store = FakeStore.fromSeed(todayTestSeed());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const WorkerDetailScreen(workerId: 'w1'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Payable'), findsOneWidget);
      expect(find.text('Net payout'), findsOneWidget);
    });

    testWidgets('normal user sees neither, with a sentence explaining why',
        (tester) async {
      final store = FakeStore.fromSeed(todayTestSeed());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const WorkerDetailScreen(workerId: 'w1'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Payable'), findsNothing);
      expect(find.text('Net payout'), findsNothing);
      expect(find.text('Rate is hidden for your role'), findsOneWidget);
      expect(
        find.text('Payout and salary are hidden for your role.'),
        findsOneWidget,
      );
    });
  });

  group('Ledger screen hides the payout strip and the add-entry button', () {
    testWidgets('admin sees both', (tester) async {
      final store = FakeStore.seeded();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LedgerScreen(
              partyId: 'lp_w01',
              partyType: LedgerPartyType.worker,
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Add entry'), findsOneWidget);
      expect(find.textContaining('Payout for'), findsOneWidget);
    });

    testWidgets(
        'normal user sees neither, with a sentence naming what is hidden',
        (tester) async {
      final store = FakeStore.seeded();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LedgerScreen(
              partyId: 'lp_w01',
              partyType: LedgerPartyType.worker,
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Add entry'), findsNothing);
      expect(find.textContaining('Payout for'), findsNothing);
      expect(
        find.text('Payout and salary are hidden for your role.'),
        findsOneWidget,
      );
    });
  });

  group('the bottom navigation differs by role', () {
    testWidgets('admin gets five tabs, Workers and Settings included',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
        ),
      );
      await _settle(tester);

      // findsWidgets, not findsOneWidget: several of these screens' own
      // AppBar titles repeat the tab label (e.g. the Workers screen's AppBar
      // also says "Workers"), so more than one match is expected.
      for (final tab in ['Today', 'Workers', 'Register', 'Ledger', 'Settings']) {
        expect(find.text(tab), findsWidgets, reason: 'missing $tab tab');
      }
      expect(find.text('Bills'), findsNothing);
    });

    testWidgets(
        'normal user gets four tabs - Workers and Settings removed, Bills added',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
        ),
      );
      await _settle(tester);

      for (final tab in ['Today', 'Register', 'Ledger', 'Bills']) {
        expect(find.text(tab), findsWidgets, reason: 'missing $tab tab');
      }
      expect(find.text('Workers'), findsNothing);
      expect(find.text('Settings'), findsNothing);
    });
  });

  group('a normal user has real access to billing, not a placeholder', () {
    testWidgets(
        'the Bills tab is the quick-create shortcut, and posting a bill '
        'from it works end to end with no overflow on a phone screen',
        (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Bills'));
      await _settle(tester);
      expect(find.text('New bill'), findsOneWidget);

      await tester.tap(find.text('New bill'));
      await _settle(tester);
      // `vocab.billLabel` for a customer is "Sales bill" - see
      // `LedgerVocabulary.billLabel`.
      expect(find.text('New sales bill'), findsOneWidget);
      expect(find.text('No customer chosen'), findsOneWidget);

      // Pick a seeded customer from the inline picker rather than typing a
      // new one - exercises the "party pre-filled-and-locked... or a party
      // picker" requirement from the no-partyId path.
      await tester.tap(find.text('Change'));
      await _settle(tester);
      expect(find.text('Rao Construction'), findsWidgets);
      await tester.tap(find.text('Rao Construction').last);
      await _settle(tester);
      expect(find.text('No customer chosen'), findsNothing);

      // One line item - description, quantity, rate, in that order in the
      // widget tree (see `_LineItemCard`).
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Site labour - November');
      await tester.enterText(fields.at(1), '1');
      await tester.enterText(fields.at(2), '12000');
      await _settle(tester);
      expect(find.text('₹12,000'), findsWidgets,
          reason: 'the live subtotal/total must update as the line is '
              'typed');

      await tester.tap(find.text('Post sales bill'));
      await _settle(tester);
      // The confirm dialog from §2.6 of docs/billing-requirements.md: no
      // draft state, but a confirmation before the immediate, admin-void-only
      // post.
      expect(find.text('Post now'), findsOneWidget);
      await tester.tap(find.text('Post now'));
      await _settle(tester);

      // Back on the Bills tab's party picker - the quick-create shortcut's
      // landing page, per `QuickBillScreen`'s own doc comment - with no
      // overflow anywhere along the way (the whole point of this test file).
      expect(find.text('New bill'), findsOneWidget);
    });
  });
}
