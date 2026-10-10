# Customer billing — requirements

**Status: locked. This is what we are building.** Confirmed 2026-10-10 —
the owner's client signed off on sales billing.

This is the spec to build against. The full discovery history — why each
decision was made, the forks that were considered and ruled out, the owner's
reference screenshots, the scenario catalogue — lives in
[`billing-discussion.md`](./billing-discussion.md). That document is a
record of how we got here; this one is the reference for what "here" is.
If the two ever disagree, this file wins for *what to build*, and
`billing-discussion.md` wins for *why*.

---

## 1. What this feature is

Sales invoicing to customers, plus purchase-bill recording from suppliers,
on **one shared ledger engine** — not two separate systems. A sale to a
customer and a bill received from a supplier are the same kind of event
(money changes hands against an account) seen from opposite directions.

| | Sales bill | Purchase bill |
|---|---|---|
| Party | Customer | Supplier |
| Who creates it | The business (you) | The business, recording someone else's bill |
| Effect | Increases what the customer owes you | Increases what you owe the supplier |
| Status | **New — being built now** | Already exists (feature 3, the supplier ledger) |

## 2. Locked requirements

Each one is a direct answer the owner gave. Nothing here is a guess.

### 2.1 — Line items, not a single amount

A bill is **itemized**. Each line has a description, a quantity, and a
rate; the line's amount (`quantity × rate`) and the bill's subtotal (sum of
lines) are always computed, never typed in directly.

### 2.2 — Discount is optional, and bill-level

One discount field per bill, not per line. It is a **flat rupee amount**,
not a percentage — chosen because a flat amount composes cleanly with any
mix of line rates, with no rounding ambiguity. It reduces the bill's total;
it has no effect on the GST/tax field (below), which is never recalculated
from anything.

**Total = subtotal − discount.**

### 2.3 — GST is a reference field, not a tax engine

A bill carries a GSTIN field and a tax-amount field. Both are optional,
unvalidated, and **not calculated from anything** — no CGST/SGST/IGST
split, no HSN/SAC codes, no rate table, no rounding rule. The owner types a
number if they want one recorded; the app does no tax arithmetic anywhere.

This applies symmetrically — the same two fields appear on both a sales
bill (to a customer) and a purchase bill (recorded from a supplier).

**Open question, not yet answered:** is the owner actually GST-registered?
If yes, "reference field only" may not be legally sufficient on its own —
see §4.

### 2.4 — Payment mode is a structured field

Not free text. Every payment recorded has a mode: **Cash, UPI, Bank
transfer, or Cheque.** This exists so payments can later be totaled or
filtered by mode (e.g. reconciling against a bank statement).

### 2.5 — Payable / receivable = billed − paid − credit notes

The dashboard figure (what a customer owes you, or what you owe a
supplier) is the account's full running balance — bills increase it,
payments reduce it, **and credit notes reduce it too**, the same way a
payment does. This is not a new formula; it's the ledger's existing
signed-balance convention, applied to the new `customer` party type the
same way it already works for workers and suppliers.

### 2.6 — Bills and payments post immediately

No draft state, no review queue. The flow is: fill in the bill → confirm
dialog → posted. This is true for **any signed-in user, not admin-only** —
a normal user can create and post a bill or record a payment on a
customer/supplier account directly, because the owner's existing role
design already grants this (`Role.canCreateBills`).

### 2.7 — No deleting. Only voiding.

Once a bill or payment is posted, it can never be hard-deleted. The only
way to reverse it is to **void** it — which keeps the record and its
reason visible forever, but removes its effect from the account balance.

- Voiding requires a reason.
- Voiding is **admin-only** — a normal user who posts a mistaken bill
  cannot undo it themselves; an admin must void it.
- This rule applies to **bills and payments on customer/supplier accounts
  only.** The pre-existing worker-ledger entries (advances, fines,
  deductions) are unchanged — an admin can still delete one of those, same
  as today.

  *Note: the admin-only part of this rule is derived from how this app
  already handles payroll locking (same shape: a reason required, admin
  only), not something the owner was asked directly. Flagged for
  confirmation, not treated as equally certain as the six decisions above.*

## 3. What stays open

| Question | Why it matters | Current state |
|---|---|---|
| **Is the business GST-registered?** | If yes, a plain reference field may not be enough to issue a legal tax invoice. | Not answered. §2.3 ships regardless; revisit before real tax invoices go out. |
| **Bill numbering scheme** | GST law requires consecutive, gapless, per-financial-year numbering if registered. Multiple devices posting bills can collide. | Shipping a bare per-business sequential integer. **Explicitly not GST-legal as built.** See `Bill.billNumber`'s doc comment in code. |
| **Can a normal user void their own mistake?** | Derived from the payroll-lock precedent, not asked directly. | Admin-only, as shipped. Confirm or change. |

## 4. The data model, as built

Contract landed in `lib/src/core/enums.dart`, `lib/src/models/bill.dart`,
`lib/src/models/bill_line_item.dart`, `lib/src/models/ledger.dart`,
`lib/src/repositories/repositories.dart`. This section is a reference, not
the source of truth — read the code's doc comments for the full reasoning.

```dart
enum LedgerPartyType { worker, supplier, customer }   // customer is new

enum PaymentMode { cash, upi, bank, cheque }           // new

class BillLineItem {
  String description;
  double quantity;
  double rate;
  double get amount => quantity * rate;                // derived
}

class Bill {
  String id;
  String partyId;                 // the customer or supplier
  int billNumber;                 // PROVISIONAL — see §3
  DateTime date;
  List<BillLineItem> lineItems;
  double? discount;                // flat amount, optional
  String? gstin;                   // reference only
  double? taxAmount;                // reference only
  String? note;
  DateTime? createdAt;
  String? createdBy;                // actor who posted it — any role
  DateTime? voidedAt;               // admin-only to set
  String? voidedBy;
  String? voidReason;               // required when voided

  double get subtotal;              // sum of line amounts, derived
  double get total;                 // subtotal − discount, derived
}

// LedgerEntry gained:
PaymentMode? paymentMode;           // on payment entries
DateTime? voidedAt;
String? voidedBy;
String? voidReason;
bool get isVoided => voidedAt != null;
```

**Sign convention** (already proven for worker/supplier, now extended):
a positive account balance always means *the party owes the business*.

| Entry type | Customer | Supplier |
|---|---|---|
| Bill (invoice issued to customer / bill received from supplier) | debit — raises what they owe | credit — raises what we owe |
| Payment | credit — reduces what they owe | debit — reduces what we owe |
| Credit note | credit — reduces what they owe | debit — reduces what we owe |

**Role capabilities** (`lib/src/core/roles.dart`):

| Capability | Admin | Normal user |
|---|---|---|
| `canCreateBills` — post a bill or payment | ✓ | ✓ |
| `canVoidLedgerEntries` — reverse a posted bill/payment | ✓ | ✗ |
| `canRecordLedgerEntries` — worker advances/fines only, unchanged | ✓ | ✗ |

**Repositories:** `LedgerRepository.voidEntry(partyId, entryId, {by, reason})`,
new `BillRepository` (create/get/watch/void a bill, posts its backing
`LedgerEntry` atomically). Both interfaces only — Firebase/fake
implementations are the next build phase.

## 5. Acceptance criteria

Each is a starting state, an action, and an observable outcome — ready for
QA to turn directly into tests.

1. A bill with three line items and no discount totals to the exact sum of
   its line amounts.
2. A bill with a discount posts a ledger entry for the **post-discount**
   total, not the pre-discount subtotal.
3. A sales bill posted to a customer increases their balance (what they
   owe the business) by exactly the bill's total.
4. A purchase bill recorded from a supplier increases the business's
   payable (what the business owes them) by exactly the bill's total.
5. A payment recorded against a customer reduces their balance; a payment
   recorded against a supplier reduces the business's payable.
6. A credit note posted to a supplier reduces the business's payable by
   the credit amount.
7. The dashboard "total receivable"/"total payable" figure always equals
   the full signed balance, including credit notes — never a simplified
   "billed minus paid" that ignores them.
8. Voiding a bill removes its effect from the account balance, but the
   bill and its void reason remain visible in history.
9. A normal user can post a bill or a payment.
10. A normal user **cannot** void anything — attempting to returns a
    permission error, not a silent no-op.
11. A normal user still cannot touch an existing worker-advance/fine entry
    — unchanged from today.
12. A blank GSTIN or tax-amount field never blocks posting a bill — both
    are optional in every case.
13. Changing the tax-amount field never changes the bill's `total` — they
    are computed independently.

## 6. Build sequence from here

1. ~~Contract~~ — done (`Bill`, `BillLineItem`, void mechanism, role split).
2. **Dev**: Firebase + fake implementations of `BillRepository` and the
   updated `LedgerRepository`; update `LedgerVocabulary` for the `customer`
   party type (currently broken by the contract change, expected).
3. **Dev**: screens — Create Bill (design in progress), customer
   receivables dashboard, void action on an admin's bill view.
4. **QA**: tests against §5 above.
5. Revisit §3 (GST registration, numbering, void scope) before any bill
   issued through this app is treated as a legal document.
