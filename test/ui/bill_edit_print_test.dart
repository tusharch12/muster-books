// Covers the two new `BillDetailScreen` actions added on top of the
// existing void/WhatsApp ones:
//
//  * "Edit" - purchase bills only, admin-only, hidden once voided - which
//    under the hood voids the mistaken bill (auto-supplied reason) and
//    posts a corrected replacement, presented to the admin as one action.
//    See `CreateBillScreen.editing`'s doc comment for why this is a
//    void-then-recreate rather than a true in-place edit.
//  * "Print" - both directions, voided or not, no role gate - a read-only
//    PDF export via the same `printing` pattern `muster_screen.dart` uses.
//
// Deliberately does not try to assert anything about a real PDF viewer or
// print dialog opening - `BillExport.buildPdf` has its own unit tests in
// `bill_export_test.dart` for the document's content; this file only checks
// that the action is visible (or not) in the right states, and that the
// edit flow actually voids-and-recreates correctly end to end against the
// fake repositories.

import 'package:flutter/material.dart';
import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/discount.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/data/fakes/seed_data.dart';
import 'package:flutter_app/src/models/bill.dart';
import 'package:flutter_app/src/models/bill_line_item.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/ledger.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/repositories/repositories.dart';
import 'package:flutter_app/src/ui/ledger/bill_detail_screen.dart';
import 'package:flutter_app/src/ui/theme/app_theme.dart';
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

/// One supplier with a non-voided purchase bill (with a deliberate typo in
/// its one line, "Cemant") and one already-voided purchase bill, plus one
/// customer with a non-voided sales bill - enough to exercise every branch
/// of both new actions without pulling in the full demo seed.
SeedBundle _seed() {
  final date = dateOnly(DateTime.now()).subtract(const Duration(days: 1));
  const purchaseLines = [
    BillLineItem(
      description: 'Cemant',
      quantity: 10,
      rate: 450,
      discount: Discount(type: DiscountType.flat, value: 50),
    ),
  ];
  const saleLines = [
    BillLineItem(description: 'Labour', quantity: 2, rate: 1000),
  ];

  final purchaseBill = Bill(
    id: 'bill_purchase',
    partyId: 'sup_1',
    billNumber: 10,
    date: date,
    lineItems: purchaseLines,
    gstPercent: 18,
    note: 'October delivery',
    createdAt: date,
    createdBy: 'Owner',
  );
  final voidedPurchaseBill = Bill(
    id: 'bill_purchase_voided',
    partyId: 'sup_1',
    billNumber: 11,
    date: date,
    lineItems: purchaseLines,
    createdAt: date,
    createdBy: 'Owner',
    voidedAt: date,
    voidedBy: 'Owner',
    voidReason: 'Posted against the wrong supplier',
  );
  final saleBill = Bill(
    id: 'bill_sale',
    partyId: 'cust_1',
    billNumber: 12,
    date: date,
    lineItems: saleLines,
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
      LedgerParty(
        id: 'sup_1',
        partyType: LedgerPartyType.supplier,
        name: 'ABC Traders',
      ),
      LedgerParty(
        id: 'cust_1',
        partyType: LedgerPartyType.customer,
        name: 'Rao Construction',
      ),
    ],
    ledgerEntries: const {},
    lockedCycleKeys: const {},
    bills: {
      'bill_purchase': purchaseBill,
      'bill_purchase_voided': voidedPurchaseBill,
      'bill_sale': saleBill,
    },
    billCounter: 12,
  );
}

void main() {
  group('Edit action - visibility', () {
    testWidgets('shown for a non-voided purchase bill, to an admin', (
      tester,
    ) async {
      final store = FakeStore.fromSeed(_seed());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const BillDetailScreen(billId: 'bill_purchase'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.byTooltip('Edit this bill'), findsOneWidget);
    });

    testWidgets(
      'hidden for a sales (customer) bill - edit is purchase-bills-only',
      (tester) async {
        final store = FakeStore.fromSeed(_seed());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fakeStoreProvider.overrideWithValue(store),
              sessionProvider.overrideWith((ref) => Stream.value(_admin)),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const BillDetailScreen(billId: 'bill_sale'),
            ),
          ),
        );
        await _settle(tester);

        expect(find.byTooltip('Edit this bill'), findsNothing);
        // Print is unaffected by direction - still there on a sales bill.
        expect(find.byTooltip('Print this bill'), findsOneWidget);
      },
    );

    testWidgets('hidden for an already-voided purchase bill - nothing left '
        'to correct once voided', (tester) async {
      final store = FakeStore.fromSeed(_seed());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fakeStoreProvider.overrideWithValue(store),
            sessionProvider.overrideWith((ref) => Stream.value(_admin)),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const BillDetailScreen(billId: 'bill_purchase_voided'),
          ),
        ),
      );
      await _settle(tester);

      expect(find.byTooltip('Edit this bill'), findsNothing);
      expect(
        find.byTooltip('Void this bill'),
        findsNothing,
        reason: 'already voided - nothing left to void either',
      );
      // A voided bill still prints fine - it is just a document.
      expect(find.byTooltip('Print this bill'), findsOneWidget);
    });

    testWidgets(
      'hidden for a normal user, even on an otherwise-editable purchase '
      'bill - editing voids under the hood, the stricter of the two '
      'relevant role gates',
      (tester) async {
        final store = FakeStore.fromSeed(_seed());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fakeStoreProvider.overrideWithValue(store),
              sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const BillDetailScreen(billId: 'bill_purchase'),
            ),
          ),
        );
        await _settle(tester);

        expect(find.byTooltip('Edit this bill'), findsNothing);
      },
    );
  });

  group('Print action - both directions, voided or not', () {
    testWidgets('present for a sales bill, a purchase bill and a voided '
        'purchase bill alike - a read-only export, not gated like void/edit', (
      tester,
    ) async {
      final store = FakeStore.fromSeed(_seed());
      for (final billId in [
        'bill_sale',
        'bill_purchase',
        'bill_purchase_voided',
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fakeStoreProvider.overrideWithValue(store),
              sessionProvider.overrideWith((ref) => Stream.value(_normalUser)),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: BillDetailScreen(billId: billId),
            ),
          ),
        );
        await _settle(tester);

        expect(
          find.byTooltip('Print this bill'),
          findsOneWidget,
          reason: 'bill $billId',
        );
      }
    });
  });

  group('Edit flow - void the mistake, post the correction', () {
    testWidgets(
      'saving a correction voids the original bill with an auto-supplied '
      'reason (never prompting the admin to type one) and posts a fresh '
      'bill carrying the corrected value, landing back past the old '
      "bill's own detail screen",
      (tester) async {
        final store = FakeStore.fromSeed(_seed());
        final navigatorKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fakeStoreProvider.overrideWithValue(store),
              sessionProvider.overrideWith((ref) => Stream.value(_admin)),
            ],
            child: MaterialApp(
              navigatorKey: navigatorKey,
              theme: AppTheme.light(),
              // A stand-in for the Bills tab underneath - real navigation is
              // Bills tab -> BillDetailScreen -> CreateBillScreen, and the
              // save flow is expected to pop back past both of the latter two.
              home: const Scaffold(body: Text('Bills tab stand-in')),
            ),
          ),
        );
        await _settle(tester);

        navigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const BillDetailScreen(billId: 'bill_purchase'),
          ),
        );
        await _settle(tester);

        await tester.tap(find.byTooltip('Edit this bill'));
        await _settle(tester);

        // Correction mode's own title, and every field pre-filled from the
        // bill being corrected - including the typo this whole feature exists
        // to fix.
        expect(find.text('Edit purchase bill'), findsOneWidget);
        expect(find.text('Cemant'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Cemant'),
          'Cement',
        );
        await _settle(tester);

        await tester.tap(
          find.widgetWithText(FilledButton, 'Save corrected bill'),
        );
        await _settle(tester);

        // Confirm dialog reads as a correction, not a brand-new post.
        expect(find.text('Save this correction?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Save now'));
        await _settle(tester);

        // Landed back at the stand-in - both the create screen and the old
        // bill's own detail screen were popped.
        expect(find.text('Bills tab stand-in'), findsOneWidget);

        final original = store.bills['bill_purchase']!;
        expect(
          original.isVoided,
          isTrue,
          reason:
              'the mistaken bill must be voided, never left posted '
              'alongside its replacement',
        );
        expect(original.voidedBy, 'Owner');
        expect(
          original.voidReason,
          contains('Edited by Owner'),
          reason: 'the reason is auto-supplied, never typed by the admin',
        );

        final replacements = store.bills.values.where(
          (b) => b.partyId == 'sup_1' && b.id != 'bill_purchase' && !b.isVoided,
        );
        expect(
          replacements,
          hasLength(1),
          reason: 'exactly one corrected replacement, not zero and not two',
        );
        final replacement = replacements.single;
        expect(replacement.lineItems.single.description, 'Cement');
        expect(replacement.lineItems.single.quantity, 10);
        expect(replacement.lineItems.single.rate, 450);
        expect(
          replacement.lineItems.single.discount,
          const Discount(type: DiscountType.flat, value: 50),
          reason:
              "every other field carries over unchanged - this wasn't "
              'the thing being corrected',
        );
        expect(replacement.gstPercent, 18);
        expect(replacement.note, 'October delivery');
      },
    );
  });
}
