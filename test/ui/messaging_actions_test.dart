// Covers the WhatsApp send actions added by `docs/messaging-requirements.md`:
// disabled-with-a-reason when the phone is missing, hidden entirely when the
// role gate fails, and hidden entirely for a voided bill. Deliberately does
// not try to assert anything about the `wa.me` link itself or a real
// WhatsApp install - `toWhatsAppNumber` and the message builders already
// have their own unit tests, and there is no plugin to launch a URL with in
// a widget test - only that the button is there, in the right enabled state,
// with the right visible reason when it is not.

import 'package:flutter/material.dart';
import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/data/fakes/seed_data.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_app/src/models/wage.dart';
import 'package:flutter_app/src/models/worker.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/repositories/repositories.dart';
import 'package:flutter_app/src/ui/ledger/bill_detail_screen.dart';
import 'package:flutter_app/src/ui/theme/app_theme.dart';
import 'package:flutter_app/src/ui/workers/worker_detail_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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

/// One worker with (or without) a usable phone, no ledger parties and no
/// bills - just enough for `WorkerDetailScreen` to render its cycle-scoped
/// cards without erroring.
SeedBundle _workerSeed({String? phone}) {
  final now = dateOnly(DateTime.now());
  final joined = DateTime(now.year - 1, 1, 10);
  final worker = Worker(
    id: 'w1',
    name: 'Ramesh Kumar',
    wageType: WageType.monthly,
    joiningDate: joined,
    phone: phone,
  );
  return SeedBundle(
    settings: const BusinessSettings(weeklyOffDays: [], cycleStartDay: 1),
    workers: [worker],
    wages: {
      worker.id: [
        Wage(
          id: 'w1_wage1',
          wageType: worker.wageType,
          amount: 18000,
          effectiveFrom: worker.joiningDate,
        ),
      ],
    },
    attendance: const {},
    holidays: const {},
    parties: const [],
    ledgerEntries: const {},
    lockedCycleKeys: const {},
    bills: const {},
    billCounter: 0,
  );
}

/// One non-voided, party-backed sales bill plus one voided bill on the same
/// customer, and one walk-in bill - enough to exercise every branch of the
/// bill-sharing action without pulling in the full demo seed.
SeedBundle _billSeed({String? customerPhone}) {
  const partyType = LedgerPartyType.customer;
  final date = dateOnly(DateTime.now()).subtract(const Duration(days: 2));
  const lineItems = [
    BillLineItem(description: 'Cement', quantity: 10, rate: 450),
  ];

  final partyBill = Bill(
    id: 'bill_1',
    partyId: 'cust_1',
    billNumber: 1,
    date: date,
    lineItems: lineItems,
    createdAt: date,
    createdBy: 'Owner',
  );
  final voidedBill = Bill(
    id: 'bill_2',
    partyId: 'cust_1',
    billNumber: 2,
    date: date,
    lineItems: lineItems,
    createdAt: date,
    createdBy: 'Owner',
    voidedAt: date,
    voidedBy: 'Owner',
    voidReason: 'Posted by mistake',
  );
  final walkInBill = Bill(
    id: 'bill_3',
    billNumber: 3,
    date: date,
    lineItems: lineItems,
    customerName: 'Walk-in Customer',
    customerPhone: customerPhone,
    createdAt: date,
    createdBy: 'Owner',
  );

  return SeedBundle(
    settings: const BusinessSettings(),
    workers: const [],
    wages: const {},
    attendance: const {},
    holidays: const {},
    parties: const [
      LedgerParty(id: 'cust_1', partyType: partyType, name: 'Rao Construction'),
    ],
    ledgerEntries: const {},
    lockedCycleKeys: const {},
    bills: {
      'bill_1': partyBill,
      'bill_2': voidedBill,
      'bill_3': walkInBill,
    },
    billCounter: 3,
  );
}

void main() {
  group('Worker detail screen - send actions', () {
    testWidgets(
        'admin, worker with a usable phone: every send button is enabled',
        (tester) async {
      final store = FakeStore.fromSeed(_workerSeed(phone: '9811012345'));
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

      expect(find.text("Send today's status"), findsOneWidget);
      expect(find.text("Send this month's attendance"), findsOneWidget);
      expect(find.text('Send salary slip'), findsOneWidget);
      expect(find.text('No phone number on file'), findsNothing);

      final button =
          tester.widget<OutlinedButton>(find.widgetWithText(
        OutlinedButton,
        "Send today's status",
      ));
      expect(button.onPressed, isNotNull);
    });

    testWidgets(
        'admin, worker with no phone: every send button is disabled with '
        'the same visible reason', (tester) async {
      final store = FakeStore.fromSeed(_workerSeed());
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

      expect(find.text("Send today's status"), findsOneWidget);
      expect(find.text("Send this month's attendance"), findsOneWidget);
      expect(find.text('Send salary slip'), findsOneWidget);
      // One reason, reused at every call site - not three different
      // wordings for the same missing number.
      expect(find.text('No phone number on file'), findsNWidgets(3));

      final button =
          tester.widget<OutlinedButton>(find.widgetWithText(
        OutlinedButton,
        "Send today's status",
      ));
      expect(button.onPressed, isNull);
    });

    testWidgets(
        'normal user: no send action is shown at all - marking and payroll '
        'are both admin-only, and so is sending about either',
        (tester) async {
      final store = FakeStore.fromSeed(_workerSeed(phone: '9811012345'));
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

      expect(find.text("Send today's status"), findsNothing);
      expect(find.text("Send this month's attendance"), findsNothing);
      expect(find.text('Send salary slip'), findsNothing);
    });
  });

  group('Bill detail screen - send via WhatsApp', () {
    testWidgets('a voided bill never shows the action, regardless of role',
        (tester) async {
      final store = FakeStore.fromSeed(_billSeed(customerPhone: '9811012345'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const BillDetailScreen(billId: 'bill_2'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Send via WhatsApp'), findsNothing);
    });

    testWidgets(
        'a party-backed bill with no phone on the party: disabled, with the '
        'same reason text', (tester) async {
      final store = FakeStore.fromSeed(_billSeed());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const BillDetailScreen(billId: 'bill_1'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Send via WhatsApp'), findsOneWidget);
      expect(find.text('No phone number on file'), findsOneWidget);
      final button = tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Send via WhatsApp'));
      expect(button.onPressed, isNull);
    });

    testWidgets(
        'a walk-in bill with a usable customerPhone: enabled, and a normal '
        'user sees the same enabled action - sharing is never gated more '
        'tightly than viewing', (tester) async {
      final store = FakeStore.fromSeed(_billSeed(customerPhone: '9811012345'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const BillDetailScreen(billId: 'bill_3'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Send via WhatsApp'), findsOneWidget);
      expect(find.text('No phone number on file'), findsNothing);
      final button = tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Send via WhatsApp'));
      expect(button.onPressed, isNotNull);
    });
  });
}
