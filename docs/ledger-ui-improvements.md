# Ledger & billing improvements — technical spec

**Status: three owner-reported suggestions, verified against the running
code, ready to build.** Unlike `billing-requirements.md` or
`messaging-requirements.md`, none of these are open forks — each has one
clearly correct shape. This is a build spec, not a discussion document.

Addressed to tech lead for the model-level pieces (#1, #2). #3 is UI-only
and is dev's, included here so all three ship from one coherent spec
rather than three disconnected tickets.

---

## 1. Add Supplier: collect phone and address

### Current state (verified)

`addParty`/`addSupplier`/`addCustomer` (`lib/src/providers/ledger_providers.dart:143-158`)
take only a `name`. The actual UI (`lib/src/ui/ledger/ledger_accounts_screen.dart`,
the add-party dialog) is a single `TextField` — name only.

`LedgerParty` (`lib/src/models/ledger.dart`) already has a `phone` field —
added in an earlier pass specifically because a reference screenshot the
owner sent showed searching parties by phone number. **It is on the model
today and goes completely unused**: no form sets it, no screen reads it.
There is no `address` field anywhere on the model.

### What to build

**Model** (`lib/src/models/ledger.dart`, tech lead):
- Add `final String? address;` to `LedgerParty`, following the exact house
  convention `phone` already uses one field above it — nullable,
  unvalidated at the model layer (same as `Worker.phone`,
  `LedgerParty.phone`). Wire through `copyWith`/`toMap`/`fromMap`.

**Provider** (`lib/src/providers/ledger_providers.dart`, dev):
- `addParty`/`addSupplier`/`addCustomer` need `phone`/`address` optional
  parameters, threaded into the `LedgerParty` they construct. `phone`
  already exists on the model, so this is a provider-and-UI gap, not a
  model gap, for that field specifically; `address` needs the model change
  above first.

**UI** (`lib/src/ui/ledger/ledger_accounts_screen.dart`, dev):
- Replace the single-`TextField` dialog with a small form: Name
  (required, as today), Phone (optional), Address (optional, multi-line).
  Follow the exact field style `worker_form_screen.dart` already uses for
  `Worker.phone` — same labels, same "(optional)" convention, same lack of
  format validation.

### Open question for the owner, not a blocker

Should phone/address apply to **customers only, suppliers only, or both**?
The owner's phrasing ("Add Supplier") named suppliers specifically, but
the original reference screenshot that justified adding `phone` to the
model in the first place was a *customer* receivables screen. Building
this once for both party types costs nothing extra (same dialog, same
model field) and is recommended — flag it rather than silently restricting
to suppliers only.

---

## 2. Bill number: let it be typed for a purchase bill, not just assigned

### Current state (verified)

`Bill.billNumber` (`lib/src/models/bill.dart:141`) is a single `int`,
always auto-assigned by the same per-business sequential counter
(`FirebaseBillRepository.createBill`'s `runTransaction` against
`/businesses/{bizId}/counters/billNumber`) — **regardless of whether the
bill is a sales bill or a purchase bill.** `create_bill_screen.dart` has
no UI for it at all; it is invisible until the bill posts.

### The real problem this surfaces, not just "add a field"

Auto-numbering is *correct* for a sales bill (a bill you issue to a
customer) — that is exactly what GST's eventual numbering requirement is
about, and the existing `PROVISIONAL` doc comment on `billNumber` already
flags that the current counter doesn't yet satisfy it.

Auto-numbering is **wrong** for a purchase bill (a bill you record from a
supplier). The supplier already put a real number on their own invoice —
what the business needs to record is *their* number, for matching against
the physical paper and for any future reconciliation, not an internal
counter value that has nothing to do with the supplier's own paperwork.
Today, recording a purchase bill silently assigns it a number from the
same sequence a sales bill would get, which means that number means
nothing to anyone outside this app.

These are two different fields wearing one name.

### What to build

**Model** (`lib/src/models/bill.dart`, tech lead):
- Split `billNumber` by direction. Recommended shape:
  - Keep `billNumber` (`int`) as the **auto-assigned, internal** sequence —
    still generated for every bill regardless of direction, since it's
    useful as a stable short identity ("Bill #337") independent of what
    follows.
  - Add `final String? externalReference;` (naming your call — alternatives:
    `supplierBillNumber`, `referenceNumber`) — **free text, optional,
    unvalidated**, meant specifically for a purchase bill to carry the
    supplier's own invoice/bill number. Null for a sales bill; the UI
    should only ever show this field when the bill's party is a supplier.
  - Document explicitly on both fields that `billNumber` is this app's own
    identity and `externalReference` is someone else's, so the distinction
    survives into whoever reads this model next.

**UI** (`lib/src/ui/ledger/create_bill_screen.dart`, dev):
- When creating a bill against a **supplier**, show a "Supplier's bill
  number (optional)" text field, wired to `externalReference`.
- When creating a bill against a **customer**, do not show this field at
  all — a sales bill has no "someone else's number" to record.
- Display `externalReference` on `bill_detail_screen.dart` and in the Bills
  tab's list rows when present, so it's visible without opening the bill.

### Open question for the owner, not a blocker

Should `externalReference` be searchable (e.g. "find the bill where the
supplier's number was INV-4521") in a future pass? Not required now — note
it as a reasonable follow-up, don't build search for it yet.

---

## 3. Bills and Deposits: group by date, not one flat list

### Current state (verified)

Both `lib/src/ui/ledger/bills_tab.dart` and the Deposits/Payments tab
render their entries as a single flat `ListView.builder` — every bill or
payment, in whatever order the repository returns them, with no visual
break between dates.

### What to build (dev — UI only, no model change)

Group both lists into date sections with a sticky or simple header per
section, newest first. Recommended grouping, matching how a bank
statement / chat app typically buckets dates rather than one header per
exact calendar day once history gets long:

- **Today**
- **Yesterday**
- **This week** (the rest of the last 7 days)
- **This month** (the rest of the current calendar month)
- Older: group by month (e.g. "September 2026")

Apply identically to the Bills tab and the Payments/Deposits tab — same
grouping logic, reused, not two separate implementations. A natural
location for the shared grouping function is a small helper in
`lib/src/ui/common/` so it is not duplicated between the two tabs (and is
available if the muster roll or any other date-ordered list wants the same
treatment later).

### Acceptance criteria (all three items)

1. Adding a supplier with a phone number and an address, then reopening
   their account, shows both back.
2. A bill recorded against a supplier shows a "supplier's bill number"
   field; a bill created against a customer does not show it at all.
3. `externalReference` is never required — a purchase bill with no
   supplier number on it still posts successfully.
4. The internal `billNumber` is still assigned for every bill, supplier or
   customer, exactly as today — nothing about its own numbering behaviour
   changes.
5. Opening the Bills tab for a party with bills from today, last week, and
   two months ago shows three distinct date groupings, newest first.
6. The Deposits/Payments tab groups identically to the Bills tab for the
   same party and date range.
