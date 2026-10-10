# Billing — discussion document

**Status (2026-10-10): sales billing to customers is CONFIRMED.** The owner's
client has signed off. Six decisions are now locked — see **section 10**. One
large piece — bill numbering — is still open and must not be read as settled.
This document no longer hedges Fork 1 with "if this proceeds" language; where
that phrasing still appears below in older sections, treat it as superseded by
section 10.

**Revision note (this version).** The first draft of this document was written
before some of the code changed. Three things are different now, and this
version has been corrected against the code as it actually stands:

1. The ledger sign problem this document used to flag as unresolved is
   **fixed**. See section 3.1 — it has moved from "a contradiction to settle"
   to "settled, and here is exactly how to extend it to customers".
2. A `jobId` field is now **reserved on `AttendanceEntry`**. The job-work
   deadline this document used to shout about has been met. See section 3.3 for
   what is reserved and what is still missing.
3. **Login roles have just landed** (admin and normal user), in parallel with
   this document. They create one new decision — see Fork 6 — and they create
   one conflict with billing that we cannot resolve on our own. See 3.5.
4. **The owner has sent four screenshots of another app**, showing the UX
   shape of customer billing they are pointing at: a receivables dashboard, a
   three-tab party screen (Bills / Deposits / Ledger), and a merged statement
   view. This document captured it precisely in **section 9**, mapped against
   what is already built. At the time it was written, this did not decide
   Fork 1. It now has — see point 5 below.
5. **(2026-10-10) The owner's client has confirmed sales billing to
   customers is happening.** Fork 1 is closed. Five more decisions came back
   from the owner in the same round, and one derived decision was added to
   match existing precedent in this app. All six are recorded in the new
   **section 10**, and the forks they close (1, 2, 3, 6) are marked RESOLVED
   in section 4 itself. Fork 5 (bill numbering) is explicitly **not** among
   them — it stays open, and a provisional, non-GST-legal default is being
   built in the meantime. Do not read Fork 5 as settled anywhere in this
   document.

---

## Why this document exists

Your description of the billing feature arrived cut off. All we received was:

> "billing feature (user can we "

That is not enough to build from. The word "billing" means at least six
different things in a small-business app, and they need **different database
designs**. If we guess wrong, the fix is not a small change — it is a rewrite.

So this document does three things:

1. Lays out every plausible meaning of "billing", so you can point at the right one.
2. Lists the scenarios and edge cases, so we catch the hard ones before coding.
3. Ends with **7 questions**. Answer those 7 and we can build.

This is the same method we used for attendance. There we settled day-based
marking, owner-only access, monthly + daily wage, and the calendar-days
divisor in one conversation, because the options were written down first.

**Please read the warning in section 6 about GST.** Some billing rules in India
are law, not preference. Getting those wrong can cost you money in a tax
assessment. Those items are marked **LEGAL**.

---

## 0. What we already know (facts, not guesses)

These come from your earlier answers and from the code already in the project.
Billing must fit on top of them, not fight them.

| Fact | Where it comes from |
| --- | --- |
| Small business owner, India. Rupees, GST, WhatsApp sharing. | Your earlier description |
| Firestore database, works offline, syncs later | Locked in attendance |
| A generic ledger already exists: `LedgerParty` + `LedgerEntry` | `lib/src/models/ledger.dart` |
| Party types today: `worker`, `supplier` | `lib/src/core/enums.dart` |
| Entry types today: `advance`, `fine`, `deduction`, `payment`, `bill`, `credit` | `lib/src/core/enums.dart` |
| **The sign convention is now explicit and consistent: a positive balance always means the party owes the business.** | `LedgerDirection`, `LedgerEntryType.directionFor`, `LedgerParty.balance` — all three doc comments now agree |
| **Balances are never typed in.** They are always added up from entries. | `LedgerParty.balance` doc comment |
| `LedgerEntry` already has `refType` + `refId` to link back to its cause | `lib/src/models/ledger.dart` |
| A ledger entry **cannot be edited in place** — the security rules forbid it. Corrections are opposing entries. | `firestore.rules`, `ledgers/{partyId}/entries` → `allow update: if false` |
| `AttendanceEntry` has a reserved, nullable `jobId` | `lib/src/models/attendance_entry.dart` |
| PDF + share packages are already installed (`pdf`, `printing`, `share_plus`) | `pubspec.yaml` |
| `BusinessSettings` has **no GSTIN and no state code** | `lib/src/models/business_settings.dart` |
| Feature 1 = attendance (being built now). Feature 3 = supplier ledger. | Project plan |

### Two facts that have changed since the first draft

| Was | Is now |
| --- | --- |
| "Only the owner logs in. No second user." | **Roles exist.** `Role.admin` and `Role.user` in `lib/src/core/roles.dart`, with one capability getter per permission. `canCreateBills` is there, reserved, and `false` for `Role.user` today — nothing reads it. Sign-in is now email + password, not anonymous. |
| "The ledger's sign convention contradicts its own doc comment." | **Resolved.** `defaultDirection` is deleted; `directionFor(party)` replaces it. Section 3.1 has the details. |
| "`bizId` is the owner's uid." | **Ended in Dart** — `AppUser.bizId` is a stored field now. **Not yet ended in `firestore.rules`**, which still reduces all access to `request.auth.uid == bizId` and has no match block for `users`. See 3.5; this matters for billing. |

Three things to notice, because they shape everything below:

- **The ledger engine is already generic.** `LedgerRepository.watchParties()`
  takes a party type as a parameter. If billing means "customers owe me
  money", we extend that engine. We do not build a second one.
- **The sign convention can now be trusted.** This matters more than it
  sounds. It makes the cheapest billing option (Fork 2a — a ledger line, no
  document) genuinely viable, because a balance now means one unambiguous
  thing. In the first draft we could not recommend that option honestly.
- **The security rules list every collection by name.** There is no
  `match /{document=**}` anywhere in `firestore.rules`, on purpose. So a new
  `customers`, `invoices` or `counters` collection is **denied until it is
  added to the rules file**. Billing is not finished when the Dart compiles.

---

## 1. What "billing" could mean

Six readings. They are not all exclusive — you might want two. But each one
costs different amounts of work, so we need to know which is the *main* one.

### Reading A — Sales invoice to a customer

You sell goods or services. You give the customer a bill. They pay now or later.

| | |
| --- | --- |
| Who pays | Your customer |
| The document | "Invoice INV-0045, 7 Oct 2026, Sharma Traders, 20 kg @ ₹450 = ₹9,000 + 18% GST ₹1,620 = **₹10,620**" |
| New data needed | `Customer`, `Invoice`, `InvoiceLine`, invoice counter, tax fields |
| Ledger impact | New party type `customer`. Invoice raises their balance, payment lowers it. |
| Size | **Large.** This is the biggest of the six. |

This is our **guess** at what you meant, because "billing" in Indian small
business usually means this. **It is only a guess.** Do not treat it as decided.

### Reading B — Quotation / estimate that becomes an invoice

Before the sale you send a price quote. Customer agrees. The quote turns into
an invoice without retyping.

| | |
| --- | --- |
| Who pays | Nobody yet — a quote is not a demand for money |
| The document | "Quotation QT-0012, valid 15 days, ₹10,620" |
| New data needed | Everything in Reading A, **plus** a document-status field and a conversion link |
| Ledger impact | **None until converted.** A quotation must never touch the ledger. |
| Size | Reading A **+ 25%** |

Important: a quotation has no legal number requirements, because it is not a
tax document. That makes it cheap *if* Reading A already exists, and
pointless on its own.

### Reading C — Counter quick-bill (POS)

Shop counter. Customer standing in front of you. You want the bill in 10
seconds and they pay cash immediately. No customer name, no credit.

| | |
| --- | --- |
| Who pays | Walk-in customer, paying now |
| The document | A small slip: 3 lines, total ₹640, "CASH" |
| New data needed | `Invoice` + lines, an item list with prices. **No customer master needed.** |
| Ledger impact | Possibly **none** — if it is always paid immediately, there is no balance to track. |
| Size | **Small to medium.** The cheapest real billing feature. |

This is a genuinely different product from Reading A. Reading A optimises for
*correctness and credit tracking*. Reading C optimises for *speed*. A screen
built for one is wrong for the other.

### Reading D — Recurring / subscription billing

Same amount, same customer, every month. Monthly maintenance contract, tiffin
service, rent, AMC, security-guard contract.

| | |
| --- | --- |
| Who pays | A regular customer, every cycle |
| The document | A normal invoice, generated on a schedule |
| New data needed | Reading A **plus** a `RecurringProfile` (customer, amount, day of month, start, end) |
| Ledger impact | Same as Reading A |
| Size | Reading A **+ 20%**, and it needs a background job or a "generate this month's bills" button |

Note: with no server, nothing can generate invoices while the app is closed.
So this would be a **button you press** ("create October bills"), not true
automatic billing. That is a real limitation of offline-first, and it is fine
— but you should know it now, not later.

### Reading E — Job-work / labour-contract billing, driven by attendance

You supply labour or do contract work. You bill your client for the **days
your workers actually worked**, which the attendance feature already records.

| | |
| --- | --- |
| Who pays | Your client (a contractor, a factory, a site owner) |
| The document | "Oct 2026, Site: Ansal Plaza — 8 mason-days @ ₹900 = ₹7,200; 22 helper-days @ ₹600 = ₹13,200" |
| New data needed | Reading A **plus** a `Job` model and a job-level billing rate |
| Ledger impact | Same as Reading A |
| Size | Reading A **+ 30%** |

**The deadline on this one has been met.** `AttendanceEntry.jobId` is now
reserved, so the expensive part — changing the attendance record after months
of data exists — is no longer a risk. Section 3.3 explains exactly what is
reserved and what is still missing. It is no longer the most time-sensitive
item in this document, but it is still the reading that costs the most.

### Reading F — Purchase bills from suppliers

You receive bills *from* the people you buy from, and track what you owe them.

| | |
| --- | --- |
| Who pays | **You** |
| The document | Their invoice, which you just record (date, amount, bill number) |
| New data needed | Almost nothing — `LedgerEntryType.bill` already exists for exactly this, and `forParty(supplier)` already returns `[bill, payment, credit]` |
| Ledger impact | This **is** the supplier ledger |
| Size | **Zero extra.** This is already feature 3. |

If this is what you meant by billing, then you have **two features, not
three**, and we should talk about what feature 2 should be instead.

### Side-by-side

| Reading | Payer | Needs invoice numbering? | Needs GST engine? | Needs customer master? | Extra work vs A |
| --- | --- | --- | --- | --- | --- |
| A Sales invoice | Customer | Yes | Probably | Yes | baseline |
| B Quotation → invoice | Customer (later) | No (for the quote) | Same as A | Yes | +25% |
| C Counter quick-bill | Walk-in | Yes if GST-registered | Maybe | No | much smaller |
| D Recurring | Regular customer | Yes | Same as A | Yes | +20% |
| E Job work from attendance | Client | Yes | Same as A | Yes | +30% |
| F Purchase bills | You | No | No (input side) | No — suppliers | already feature 3 |

---

## 2. Scenario and edge-case catalogue

This is the full list a careful implementer would write out. Most of these are
short questions with short answers. They are here so none is discovered
halfway through coding.

Everything in this section **assumes Reading A, C, D or E** — that is, you are
producing a bill, not just recording one you received.

### 2.1 Draft vs issued

An invoice has two very different lives.

| | Draft | Issued |
| --- | --- | --- |
| Can you change the amount? | Yes, freely | **No** — see 2.6 |
| Does it have a number? | Should **not** | Must |
| Does it hit the ledger? | No | Yes |
| Can you delete it? | Yes | **No** — see 2.6 |
| Does the customer see it? | No | Yes |

The reason drafts must not get numbers: if you number a draft and then delete
it, you have a gap in your invoice numbers. Gaps are a problem (see 2.2).

Open question for you: **do you even want drafts?** For a counter shop
(Reading C) drafts are a nuisance. For job-work billing (Reading E) they are
essential, because you build the bill up over a month.

### 2.2 Invoice numbering — the hardest technical problem here

**LEGAL.** If you are GST-registered, the invoice serial number must be
consecutive, unique within the financial year, and at most 16 characters
(letters, digits, `/` and `-` only). This is Rule 46 of the CGST Rules.
Confirm the current wording with your CA, but the shape of the rule has been
stable for years.

What that means in practice:

- Numbers restart each **financial year** (1 April – 31 March), not each
  calendar year. So `2026-27/001`, or `INV/26-27/001`.
- No gaps. A missing number invites the question "what did you hide there?"
- No reuse. Two invoices can never share a number.

Now the problem. **You are offline-first, and gapless numbering hates being
offline.**

Imagine you have two devices — your phone and a tablet at the shop.

| Time | Phone (no internet) | Tablet (no internet) |
| --- | --- | --- |
| 10:00 | Last synced number was 44 | Last synced number was 44 |
| 10:05 | Creates invoice → takes **45** | — |
| 10:07 | — | Creates invoice → takes **45** |
| 11:00 | Internet returns. Both sync. | **Two invoices numbered 45.** |

Firestore's offline mode cannot prevent this. It is not a bug we can fix with
better code; it is a property of working offline. So we must pick a strategy:

| Strategy | How it works | Cost |
| --- | --- | --- |
| **1. One device only** | We assume you bill from exactly one phone. A local counter is then safe. | Free. But if you ever add a second device, numbers break silently. |
| **2. Number only when online** | Invoice is a draft offline. The moment internet returns, the app claims the next number from a Firestore counter in a transaction. | Safe and gapless. But the customer's copy has no number until you are online. Bad at a counter. |
| **3. Per-device prefix** | Phone issues `A-045`, tablet issues `B-045`. Never collides. | Safe, no internet needed. But the series is not one consecutive run, which **may** not satisfy the rule. Ask your CA. |
| **4. Pre-allocated blocks** | While online, each device reserves a block (phone gets 101–200, tablet 201–300). | Safe. Creates gaps when a block is unused. |

**Assumption we are making unless you say otherwise: one device, strategy 1.**
Flagging it loudly because it is the kind of assumption that is invisible until
it hurts.

**This assumption has got weaker, not stronger.** Roles have landed. The
moment a second person can log in and create bills, "one device" stops being
a safe default on its own — two people usually means two phones. Fork 5 and
Fork 6 therefore have to be answered together.

### 2.3 Partial payments

Invoice ₹10,620. Customer pays ₹5,000 today, ₹5,620 next week.

Two ways to model this:

| Model | How | Good | Bad |
| --- | --- | --- | --- |
| **Ledger-only** | Invoice is a `+₹10,620` entry. Each payment is a separate entry. Balance tells you what is left. | Simple. Matches the existing engine exactly. Handles "paid ₹3,000 across three invoices" naturally. | Cannot answer "which invoice is this payment against?" |
| **Allocated** | Each payment records which invoice(s) it pays, and how much to each. | Can show per-invoice status and correct ageing. | Much more work. Allocation screens are fiddly. |

Real-world note: Indian small-business customers very often pay **round
amounts against no particular invoice** ("₹20,000 on account"). That is an
argument for ledger-only. Per-invoice allocation looks tidier but fights how
people actually pay.

### 2.4 Overpayment and advances

Invoice ₹10,620. Customer pays ₹11,000.

- The ledger handles this with no special case: balance goes to **−₹380**,
  meaning you owe them ₹380 (or they have ₹380 credit with you). Under the
  now-settled convention, that negative number has exactly one meaning, which
  is the point of fixing the convention.
- A per-invoice model needs an explicit "unapplied amount" bucket.

Separate case: the customer pays **before** any invoice exists (a deposit on an
order). Ledger-only handles that too — a negative balance with no invoice.
This is another point in favour of the ledger approach.

### 2.5 Credit notes and returns

Customer returns 5 kg of the 20 kg. You must reduce what they owe.

**LEGAL.** Under Section 34 of the CGST Act, the correct instrument is a
**credit note**, not an edit to the original invoice. A credit note is its own
document with its own number, and it refers to the original invoice. There is
also a deadline for declaring a credit note in your GST returns — broadly,
**by 30 November following the end of that financial year**, or the filing of
the annual return, whichever is earlier. Confirm the current date with your CA;
this deadline has been changed by amendment before.

Good news: `LedgerEntryType.credit` already exists and the engine is ready.
**One correction to the first draft, though:** `credit` currently resolves to
`debit` for every party, which is right for a credit note *received from a
supplier* and backwards for a credit note *issued to a customer*. See 3.1 —
this is one of the three entry types that need attention when `customer` is
added. The arithmetic is not free after all; it is cheap, but it is a change.

What is genuinely missing is the *document* side — a numbered credit note you
can print and send.

Question for you: do returns actually happen in your business? For a service
business they may be rare, and a plain discount on the next invoice is enough.

### 2.6 Cancellation vs deletion — please read this one

These are not the same thing, and the difference matters legally.

| | Delete | Cancel |
| --- | --- | --- |
| What happens to the record | Gone. No trace. | Stays, marked "CANCELLED". |
| What happens to the number | Becomes a **gap** | Stays used, visibly void |
| Ledger effect | Entry disappears | Entry reversed, both visible |
| Allowed for a draft? | Yes | N/A |
| Allowed for an issued invoice? | **No** | Yes |

**LEGAL.** An issued invoice must not vanish. If your records show invoices 44
and 46 but no 45, you will be asked to explain. The app should make silent
deletion of an issued invoice **impossible** — not discouraged, impossible.

This has a direct consequence for the existing code, in **two** places, and
the first draft only named one of them.

**In Dart.** `LedgerRepository` exposes:

```dart
Future<void> deleteEntry(String partyId, String entryId);
```

That is fine for an advance given to a worker by mistake. It is **not** fine
for an invoice entry. Either invoice-backed entries must refuse deletion, or
billing must not use this method.

**In the security rules.** `firestore.rules` currently says, for ledger
entries:

```
allow read, create, delete: if isOwner(bizId);
allow update: if false;
```

Two readings of that:

- The good half: `update: if false` means a posted entry **cannot be quietly
  edited**, server-side, by anyone. A wrong amount must be corrected with an
  opposing entry. That is exactly the audit behaviour an invoice ledger wants,
  and it is already enforced below the app, not just inside it.
- The bad half: `delete` **is** allowed. So "deletion is impossible" is not
  true today at the only layer where it would really hold. Making it true needs
  a rules change of roughly the shape
  `allow delete: if isOwner(bizId) && resource.data.get('refType','') != 'invoice'`.

That is a change to a shared file that feature 3 also depends on, so it needs
sequencing — see section 3.4.

Practical rule we would recommend: an issued invoice can only be **cancelled**
(if nothing has been paid against it and it is in the current period) or
**credit-noted** (any other time).

### 2.7 Discounts — line level or invoice level

Three places a discount can live:

| Where | Example | Tax consequence |
| --- | --- | --- |
| Line level | "20 kg @ ₹450, less 10% = ₹8,100" | Clean. GST is charged on ₹8,100. |
| Invoice level, before tax | "Subtotal ₹9,000, less ₹500, taxable ₹8,500" | Clean, but must be split back across lines if lines have different tax rates. |
| Invoice level, after tax | "Total ₹10,620, less ₹620, pay ₹10,000" | **Messy.** The tax you collected no longer matches the tax on the taxable value. |

**LEGAL-ish:** a discount shown on the face of the invoice reduces the taxable
value. A discount given *later* (a cash discount for early payment) generally
does not, unless it was agreed before the supply and is linked to the invoice.
This is a genuine trap, and the exact treatment is a question for your CA, not
for us. The safe design: **line-level discounts only.**

Assumption: you want simple line discounts, maybe a single invoice-level
discount before tax. Please confirm.

New since the first draft: a normal user may be creating the bill, so **who
is allowed to discount** is now a question too. It is a preference, not a data-
model fork — a discount limit is one number in settings — so it is not in Fork
6. Mentioned here so it is not forgotten at build time.

### 2.8 Rounding

Tax creates paise. Customers pay rupees.

- ₹9,000 × 18% = ₹1,620.00. Clean.
- ₹8,475 × 18% = ₹1,525.50. Total ₹10,000.50.

Rounding off the total to the nearest rupee is explicitly permitted (Section
170, CGST Act). So the invoice should show a **"Round off: −₹0.50"** line and a
final total of ₹10,000.

Design rules we recommend:
- Store money as whole **paise integers**, not `double`. Note: the existing
  ledger still uses `double` for `LedgerEntry.amount`. That inconsistency has
  **not** been fixed and is still a real decision to settle — it is not part of
  the sign-convention fix.
- Round **once**, at the invoice total. Never round each line and add up.
- Show the rounding as its own line so the arithmetic is checkable.

### 2.9 Multi-currency

Our guess: **you do not need this.** Rupees only.

Asking anyway, because it is cheap to confirm now and extremely expensive to
add later. If you ever export, or bill a foreign client, say so now and we will
at least store a currency code on each invoice instead of assuming `₹`.

`BusinessSettings` already has a `currencySymbol` field (defaulting to `₹`), so
the display side is half-ready. True multi-currency (exchange rates, gain/loss)
is a different and much larger thing.

### 2.10 Taxes — GST

This is the single biggest source of hidden work, and the biggest source of
legal risk. **The first question is whether it applies to you at all.**

#### Are you GST-registered?

| Your situation | What your bill is called | Tax on the bill |
| --- | --- | --- |
| Not registered (below the threshold) | Invoice / cash memo / bill | **None.** You must not charge GST. |
| Registered, regular scheme | **Tax Invoice** | Yes, CGST+SGST or IGST |
| Registered, **composition** scheme | **Bill of Supply** | **None collected from customer.** You pay a flat % yourself. |
| Registered but selling exempt goods | **Bill of Supply** | None |

**LEGAL.** A composition dealer must not collect GST, and the bill must carry
the words *"composition taxable person, not eligible to collect tax on
supplies"*. Printing a tax breakup on a composition dealer's bill is a real
violation, not a cosmetic error.

So: if you are not registered, or you are on composition, **the whole tax
engine disappears** and billing becomes dramatically smaller. That is why GST
status is one of the forks.

#### If you are registered under the regular scheme

Then the following are required fields on a tax invoice (Rule 46). This is the
honest minimum, not a wishlist:

| Field | Notes |
| --- | --- |
| Your name, address, **GSTIN** | Must be stored in settings. **Not there today** — `BusinessSettings` has no GSTIN field. |
| Serial number | Consecutive, unique in the FY, ≤16 chars (see 2.2) |
| Date of issue | |
| Customer name, address, **GSTIN** if registered | |
| For unregistered customers: name, address, place of supply **if the invoice is ₹50,000 or more** | Below that, a simple bill is acceptable |
| **HSN** code (goods) or **SAC** code (services) | Digit count required depends on your turnover |
| Description, quantity, unit | |
| Taxable value **after** discount | |
| Tax **rate and amount**, split as CGST / SGST / UTGST / IGST / cess | |
| **Place of supply** (state) for inter-state supply | |
| Whether tax is payable on **reverse charge** | |
| Signature or digital signature | A scanned signature image is normal |

#### CGST/SGST vs IGST — the one rule that drives the data model

| Your state | Customer's state | Tax split |
| --- | --- | --- |
| Maharashtra | Maharashtra | CGST 9% + SGST 9% |
| Maharashtra | Gujarat | IGST 18% |

So the app must know **your state** and **the customer's state**, and decide
the split automatically. This means:

- `BusinessSettings` needs your **state code**. It does not have one today —
  the model holds payroll policy only (weekly off, cycle start, divisor,
  overtime multiplier, backdate window, sandwich rule, currency symbol).
- `Customer` needs a **state** field, and a GSTIN if registered.
- The invoice stores the split it actually used, forever — never recomputed
  later, because tax rates change. This mirrors the rule attendance already
  lives by: `Wage` is append-only so that a raise today cannot re-price last
  month. Same principle, different feature.

#### Inclusive vs exclusive pricing

| Mode | You type | App computes |
| --- | --- | --- |
| Exclusive | ₹450/kg + 18% | Tax ₹81, line ₹531 |
| Inclusive (MRP style) | ₹531/kg including 18% | Taxable ₹450, tax ₹81 |

Retail counters usually want **inclusive** (the sticker price is the price).
B2B usually wants **exclusive**. This is a per-item or per-invoice setting, and
it is cheap to support **if decided up front** and annoying to retrofit.

#### Honest summary of GST cost

| If you are... | Tax work needed |
| --- | --- |
| Not registered | **Almost none.** Total = sum of lines. |
| Composition | Almost none, plus one mandatory declaration line |
| Registered, one state, one tax rate | Small — a single rate field |
| Registered, multiple rates, inter-state sales | **Large** — HSN, place of supply, 3-way split, rate per item |
| Turnover over the e-invoice threshold | **Out of scope.** Needs government IRP integration. Check your turnover with your CA; the threshold has been lowered several times. |

### 2.11 Item master vs free-text lines

| Approach | Example | Good | Bad |
| --- | --- | --- | --- |
| **Free text** | Type "Cement 20 bags", "₹450", "18%" every time | Nothing to set up. Works day one. | Slow. Typos. No sales-by-item report. Inconsistent tax rates. |
| **Item master** | Pick "OPC Cement 50kg" → rate and HSN fill in | Fast, consistent, enables reports | Needs an item list screen, and you must enter your items once |
| **Hybrid** | Picker, plus "or just type it" | Best of both | Slightly more code |

We would recommend the **hybrid**, and it is the natural shape: free text is
the fallback, and items you type often get saved. But confirm — if you sell
custom jobs that are never the same twice (tailoring, repairs, fabrication),
an item master is dead weight.

### 2.12 Stock / inventory coupling

Does issuing an invoice for 20 bags of cement reduce your stock from 100 to 80?

| Level | What it means | Cost |
| --- | --- | --- |
| **None** | Invoices are just paper. No quantity tracked. | Free |
| **Quantity only** | Each item has a stock number. Invoices decrement it. | Medium — but needs purchase entry to increment it, or stock only ever falls |
| **Full inventory** | Valuation, batches, expiry, negative-stock blocking | **Very large.** A separate product. |

The trap in the middle option: stock that only goes down is worse than no
stock at all, because the number is always wrong and you stop trusting it. If
you want stock, you also need **purchases** to feed it — and purchases live in
feature 3. So "quantity only" quietly couples billing to the supplier ledger.

Our recommendation: **no stock in Phase 1.** Say so if you disagree, because it
affects whether `Item` carries a quantity from the start.

### 2.13 Customer master and opening balances

- A **customer master** means a saved list: name, phone, address, GSTIN, state.
- An **opening balance** means: "Sharma Traders already owed me ₹14,000 before
  I started using this app."

Opening balances are essential for adoption. Without them your balances are
wrong on day one and you will not trust the app.

How to do it correctly, given that balances are derived and never written: the
opening balance is **an entry**, not a field. One dated entry, type
`opening` (or an existing type with a note), on the day you start. Then the
sum is still the truth. **Do not add an `openingBalance` field** to
`LedgerParty` — that breaks the "balance is always derived" rule the ledger is
built on, which is stated in `LedgerParty.balance`'s own doc comment.

Also worth deciding: can a walk-in cash customer be billed with **no master
record at all**? For Reading C this is important — forcing a name slows the
counter down.

### 2.14 Due dates, ageing, overdue

| Thing | Meaning | Needed? |
| --- | --- | --- |
| Payment terms | "Net 30 days" | Simple, useful |
| Due date | Invoice date + terms | Simple |
| Overdue flag | Today > due date and balance > 0 | Simple |
| Ageing report | "₹0–30 days: ₹12,000 / 31–60: ₹8,000 / 60+: ₹22,000" | Needs per-invoice allocation (see 2.3) |
| Reminders | WhatsApp "your ₹10,620 is overdue" | Very useful, and cheap with a share link |

Important dependency: **a true ageing report needs per-invoice payment
allocation.** If we go ledger-only, you get "Sharma Traders owes ₹22,000" but
not "of which ₹8,000 is over 60 days old". A middle path: age by *oldest unpaid
invoice* using FIFO allocation (oldest invoice paid first, automatically). That
gives a usable ageing report without manual allocation screens. We would
recommend FIFO if you want ageing.

### 2.15 Payment modes, and cheque bounce

Modes to offer: **Cash, UPI, Bank transfer, Cheque, Card, Other.**
Plus a reference field (UPI txn id, cheque number, bank name).

Cheques deserve special handling, because a cheque is not money yet:

| State | Meaning | Ledger effect |
| --- | --- | --- |
| Received | Cheque in hand, not deposited | Arguably **none** yet |
| Deposited | Given to bank, clearing | Still uncertain |
| Cleared | Money received | Reduce the balance |
| **Bounced** | Cheque failed | Balance goes back up, plus maybe a bank charge |

Two possible designs:

1. **Simple:** a cheque payment is an ordinary payment entry. If it bounces,
   you add a reversing entry. Both stay visible in the history.
2. **Tracked:** a cheque has a status you move through, and it only affects the
   balance when cleared.

The simple version is honest and much cheaper, and the reversing entry leaves
a correct audit trail. It also happens to be the only one the current rules
allow cleanly: `allow update: if false` on entries means a "status moving
through stages" model cannot edit the entry in place anyway. Recommended
unless cheques are a big part of your business.

Ask yourself: **do you actually receive cheques?** If it is all cash and UPI,
this whole subsection disappears.

### 2.16 Printing, PDF, WhatsApp

The packages are already in the project (`pdf`, `printing`, `share_plus`), and
attendance will already use them for the muster roll. So the plumbing is free.

Decisions needed:

| Question | Options |
| --- | --- |
| Paper size | A4 (office) / A5 (compact) / 3-inch thermal (counter) |
| How many copies | GST invoices traditionally show "Original for Recipient", "Duplicate for Transporter", "Triplicate for Supplier" |
| Logo and signature | Upload an image? |
| Share format | PDF attachment, or a plain-text WhatsApp summary, or both |
| Language | English only, or Hindi/regional labels too |

A plain-text WhatsApp message ("Sharma Traders — Bill 45 — ₹10,620 — thank
you") is often more useful than a PDF, because it is readable on any phone
without opening a file. Cheap to add. Worth having both.

One note: a 3-inch thermal printer is a different code path from A4 PDF
(ESC/POS over Bluetooth, not PDF rendering). If you have a counter printer,
say so — it is not a layout tweak.

### 2.17 Editing an issued invoice

The honest answer: **you cannot, cleanly.** That is the point of issuing.

But mistakes happen. Realistic options, in order of correctness:

| Situation | Correct handling |
| --- | --- |
| Typo in a name or address, amounts unchanged | An amendment is tolerable. Keep a record of the old value. |
| Wrong amount, invoice not yet given to the customer, same day | **Cancel** it and issue a new one. The number stays used and void. |
| Wrong amount, customer already has it | **Credit note** for the difference, or cancel-and-reissue if nothing is paid |
| Wrong amount, already paid, already in a filed GST return | **Credit note only.** Nothing else is legal. |

Design recommendation: allow free editing of drafts, allow nothing but
cancel/credit-note on issued invoices, and keep an edit log the way
`AttendanceEntry` already does with `editedBy` / `editedAt` / `editCount`, plus
the separate append-only `AttendanceLog` collection for the full before/after
trail. Both patterns are already established in this codebase, and
`attendance_log` is already append-only in the security rules
(`allow update, delete: if false`). Reuse the shape.

### 2.18 Smaller edge cases, listed for completeness

- Zero-amount invoice (free sample, warranty replacement) — allow or block?
- Negative line (a returned item on the same bill) — allow or force a credit note?
- Invoice dated in the past (you forgot to bill last week). Attendance already
  has `allowBackdateDays: 7` for exactly this problem. **Should billing reuse
  that setting, or get its own?** Note the collision: back-dating an invoice
  while numbers run forward produces a bill numbered after a later date — which
  looks like tampering. Safer rule: numbers follow *issue order*, not invoice
  date.
- Invoice dated in the future — block it.
- Invoice crossing the financial year (dated 31 March, issued 2 April) — which
  year's number series? (Our recommendation: the invoice date's. Worth one
  question to your CA.)
- Same customer name twice ("Sharma Traders" x2). `Worker` already solved this
  with a short `code` field. Reuse the idea.
- Deleting a customer who has invoices. `Worker` is never deleted, only
  archived — and `firestore.rules` enforces it with `allow delete: if false` on
  `workers/{workerId}`. **Customers must follow the same rule, in the rules
  file as well as in Dart.**
- Customer phone number changed after the invoice was sent.
- Rate changed since last invoice — does the new rate apply retroactively?
  `Wage` already solved this with append-only, date-effective rates, and
  `isWageCloseOnly()` in the security rules stops an old rate's amount being
  rewritten. The same pattern works for item prices if you need price history.
- Two invoices to the same customer on the same day — fine, must be allowed.
- Rounding a credit note (same rule as 2.8).
- Very long item descriptions overflowing the PDF.
- 50+ lines on one invoice — pagination and "continued" pages.
- **New:** a bill created by a normal user while the admin is offline. Who can
  edit it afterwards? Who can void it? And — the sharp one — does its ledger
  entry get posted at all, given that `canRecordLedgerEntries` is false for a
  normal user? See 3.5 and Fork 6.
- **New:** every billing query needs a composite index in
  `firestore.indexes.json` before it will run against real Firestore. The
  attendance ones are already there; billing's are not. Small, but it is a
  deploy step, not a code step.

---

## 3. Where billing touches attendance and the supplier ledger

This section is the most important technical part of the document, because it
decides whether billing is a new silo or an extension of what exists.

### 3.1 Extending the ledger to customers — the sign convention is now SETTLED

**This section used to describe a contradiction. It is fixed.** This is the
single biggest change in this revision, so it is worth stating precisely what
changed and what it buys you.

#### What was wrong, and what was done about it

`LedgerEntryType` used to carry a `defaultDirection` field — one fixed
direction per entry type. That could not be right, because two entry types
move the balance **opposite ways depending on whose account it is**. Paying a
worker settles what they owe you. Paying a supplier settles what you owe them.
One field cannot be correct for both, so anything trusting it showed the wrong
sign for one of them.

`defaultDirection` is **gone**. In its place:

```dart
LedgerDirection directionFor(LedgerPartyType party)
```

and the convention is now written down in three places that agree with each
other — the `LedgerDirection` doc comment, the `LedgerParty.balance` doc
comment, and `directionFor`'s own doc comment:

> **A positive balance means the party owes the business.** A negative balance
> means the business owes the party. Only the sentence shown on screen changes
> between party types, never the arithmetic.

The arithmetic itself is unchanged and lives in one place:

```dart
double get signedAmount =>
    direction == LedgerDirection.debit ? amount : -amount;
```

So **debit adds to the balance, credit subtracts**, and here is what
`directionFor` resolves to today:

| Entry type | `worker` | `supplier` | Reading |
| --- | --- | --- | --- |
| `advance` | debit (+) | debit (+) | They owe us more |
| `fine` | debit (+) | debit (+) | They owe us more |
| `deduction` | debit (+) | debit (+) | They owe us more |
| `bill` | credit (−) | credit (−) | We owe them (a bill received) |
| `credit` | debit (+) | debit (+) | A credit note reduces what we owe them |
| `payment` | **credit (−)** | **debit (+)** | **Party-dependent.** Paying a worker reduces what they owe us; paying a supplier reduces what we owe them. |

And which types each party may use:

```dart
static List<LedgerEntryType> forParty(LedgerPartyType party) =>
    switch (party) {
      LedgerPartyType.worker => [advance, fine, deduction, payment],
      LedgerPartyType.supplier => [bill, payment, credit],
    };
```

**Why this matters to billing, concretely.** A balance of `−₹380` on a customer
now means one thing and only one thing: you owe them ₹380. Before the fix, a
negative number needed a conversation to interpret. That is what makes the
cheapest billing option in Fork 2 ("ledger line only, no document") honest
rather than a trap — see section 5.

#### How a `customer` party type extends this

The pattern is not hypothetical. It already exists in code, in `payment`. A
sales invoice to a customer and a bill from a supplier move the balance
opposite ways **for exactly the same reason** that worker-payment and
supplier-payment do: the money is flowing the other way.

So every customer entry is the mirror of its supplier twin:

| What happened | Direction | Effect on balance | Mirror of |
| --- | --- | --- | --- |
| You invoice a customer ₹10,620 | **debit** | +10,620 — they owe you | supplier `bill`, which is credit |
| Customer pays you ₹5,000 | **credit** | −5,000 → balance ₹5,620 | supplier `payment`, which is debit |
| You issue a credit note for ₹1,180 | **credit** | −1,180 → balance ₹4,440 | supplier `credit`, which is debit |
| Customer pays ₹5,000 before any bill exists | **credit** | −5,000 — you owe them goods | (no supplier twin needed) |

So **three** of the six existing entry types are party-dependent once customers
exist: `bill`, `payment` and `credit`. Only `payment` is party-aware today.

Three ways to implement it:

| Option | How | Verdict |
| --- | --- | --- |
| **Add new entry types** — `invoice`, `receipt` — and make `credit` party-aware | `forParty(customer) => [invoice, receipt, credit]`. `directionFor` gains `invoice => debit`, `receipt => credit`, and `credit` becomes a party ternary like `payment` already is. | **Recommended.** Smallest honest change. The screen labels stay truthful ("Bill received" is wrong text for a sales invoice). |
| **Reuse `bill` / `payment` / `credit`, made party-aware** | No new enum values. All three become party ternaries. | Works arithmetically, but `bill`'s label reads "Bill received" and `forParty` would hand a customer an entry type whose name describes the opposite transaction. Confusing on screen for no saving. |
| **Fully distinct types** — `salesInvoice`, `receipt`, `salesCreditNote` | Nothing is party-dependent except the existing `payment`. | Most verbose enum, least cleverness. Defensible if you expect more party types later. |

#### The compiler will catch half of this, and only half. Read this part.

This is the most useful thing in this section for whoever writes the code.

- `LedgerEntryType.forParty` is an **exhaustive switch over `LedgerPartyType`**
  with no default branch. Adding `customer` to the enum therefore **fails to
  compile** until someone decides which entry types a customer may have. That
  is a good thing. The compiler forces the decision.
- `directionFor` is an exhaustive switch over **`LedgerEntryType`**, not over
  party. Its `payment` arm is:

  ```dart
  payment => party == LedgerPartyType.worker
      ? LedgerDirection.credit
      : LedgerDirection.debit,
  ```

  Adding `customer` **compiles cleanly** and silently resolves a customer
  payment to `debit` — the wrong way round. A receipt from a customer would
  *increase* what they owe you. `credit` (hard-coded `debit`) and `bill`
  (hard-coded `credit`) are wrong for a customer in the same silent way.

**So: one of the two switches stops you; the other does not.** Whoever adds
`customer` must change `directionFor` by hand, and the change must be pinned by
a test over every `(entryType, partyType)` pair, not left to review.

#### Acceptance criteria for the customer extension

Written so QA can turn each one into a test, whichever option above is chosen.

1. Given a customer party with balance ₹0, when an invoice entry of ₹10,620 is
   added, then the party balance is **+₹10,620**.
2. Given that customer at +₹10,620, when a receipt of ₹5,000 is added, then the
   balance is **+₹5,620**.
3. Given that customer at +₹5,620, when a credit note of ₹1,180 is added, then
   the balance is **+₹4,440**.
4. Given a customer party with balance ₹0, when a receipt of ₹5,000 is added
   with no invoice present, then the balance is **−₹5,000**, and the screen
   reads "you owe Sharma Traders ₹5,000" (or equivalent wording), never "Sharma
   Traders owes you −₹5,000".
5. Given a supplier party with balance ₹0, when a bill of ₹10,620 is added,
   then the balance is **−₹10,620** — i.e. the customer and supplier cases move
   in opposite directions for the same rupee amount.
6. For every pair in `LedgerPartyType` × `LedgerEntryType.forParty(party)`,
   `directionFor` returns a direction, and the sign of `signedAmount` matches
   the table in this section. No pair is left unasserted.
7. `LedgerParty.balance` always equals the sum of `signedAmount` over that
   party's entries, after any sequence of adds — including an add that crosses
   zero.

#### One thing still outstanding on `LedgerParty`

`LedgerParty` has `linkedWorkerId` and nothing else:

```dart
/// Set when [partyType] is [LedgerPartyType.worker].
final String? linkedWorkerId;
```

Customers will need either a `linkedCustomerId` beside it or — better — a
generic `linkedRefId`. That is a change to a file feature 3 also owns, so it
needs coordination, not a unilateral edit. It is small; it is just not free.

### 3.2 Should an invoice post to the ledger automatically?

Recommendation: **yes, and only on issue.**

| Action | Ledger effect |
| --- | --- |
| Create draft | None |
| **Issue** | Write one invoice entry, `refType: 'invoice'`, `refId: <invoiceId>` |
| Record payment | Write one receipt entry, same `refType`/`refId` if allocated |
| Cancel | Write a reversing entry. **Do not delete the original.** |
| Credit note | Write a credit entry linked to the original invoice |
| Delete draft | None — there was nothing posted |

`LedgerEntry` already has `refType` and `refId` for precisely this, described in
the code as "links an entry back to what caused it". So the hook exists. No
model change is needed for the linkage itself.

Three consequences to accept:

1. **Writes must be atomic.** Issuing an invoice writes the invoice document,
   claims the number, and writes the ledger entry. If only part lands, the
   ledger stops matching the invoice list. Firestore transactions handle this,
   but offline transactions have limits — which is yet another reason the
   numbering strategy (2.2) matters.
2. **`deleteEntry` must be blocked for invoice-backed entries, in Dart AND in
   the rules.** See 2.6. The cleanest rule:
   `LedgerRepository.deleteEntry` refuses any entry whose `refType` is
   `'invoice'`, and `firestore.rules` refuses the same delete server-side.
   Dart alone is "only as strong as the app binary" — the rules file says this
   about the balance invariant in its own words, and the same caveat applies
   here.
3. **The balance invariant is already known to be soft.** `firestore.rules`
   documents it at the top: rules cannot aggregate a subcollection, so
   `balance == sum(entries)` is held by a client transaction and repaired by
   `FirebaseLedgerRepository.recomputeBalance`. Billing inherits that
   limitation. It is acceptable for a single-owner app; it becomes more
   interesting once a second user can write entries (Fork 6).

### 3.3 The job-work case — the deadline has been met

If billing means Reading E, then attendance days become invoice lines. That is
a genuine integration, not a coincidence.

**The first draft of this document said attendance needed a field added
urgently. That has been done.** `AttendanceEntry` now holds:

```dart
/// Which job or site this day's work was supplied to.
///
/// Reserved, and unused by attendance itself. Job-work billing needs to ask
/// "how many worker-days did we supply to this client?", which the worker id
/// alone cannot answer. Nullable and additive now so that question stays
/// answerable later without migrating historical attendance.
final String? jobId;
```

Verified against the code, so this document does not drift again:

| Claim | Status |
| --- | --- |
| Field name is `jobId` (not `siteId`) | **Confirmed** |
| Type is `String?` — nullable, no default value needed | **Confirmed** |
| Present in the constructor, `copyWith`, `toMap` and `fromMap` | **Confirmed** |
| Nothing else in the repo reads or writes it | **Confirmed** — the only occurrences of `jobId` anywhere in `lib/` or `test/` are inside `attendance_entry.dart` itself |
| No payroll calculator depends on it | **Confirmed** — it is not part of the status/pay contract |

Three details that follow from the code and are worth knowing before anyone
builds on it:

1. **`toMap` writes `'jobId': jobId` unconditionally.** So every attendance
   document saved from today onward carries a `jobId` key, usually null. That
   is harmless and is what makes the field free to start using later.
2. **`copyWith` can set a `jobId` but cannot clear one.** The line is
   `jobId: jobId ?? this.jobId`, the same shape as `note` and `editedBy`. If
   "move this day to no job" ever becomes a real action, `copyWith` needs an
   explicit clear flag — `Worker.copyWith` already has `clearExitDate` as the
   precedent to copy.
3. **There is no index on `jobId`.** `firestore.indexes.json` has composite
   indexes for attendance on `dateKey`/`workerId`/`cycleKey`, and nothing on
   `jobId`. A job-work invoice query ("all marks in cycle 2026-10 for job X")
   needs a new composite index added and deployed.

#### What Reading E still requires

| Need | Change | Owner | Status |
| --- | --- | --- | --- |
| Know which client's site a day was worked at | `jobId` on `AttendanceEntry` | Attendance | **Done — reserved** |
| Pick the site while marking attendance | A selector on the Today screen | Attendance | **Not built.** No UI writes `jobId`. |
| A job/site, belonging to a customer | New `Job` model | Billing | Not built |
| A billing rate per job and worker category — different from the worker's own wage | New rate model | Billing | Not built |
| Build an invoice from a date range + site | Query attendance, group, produce lines | Billing | Not built, and needs a new index |

Three things worth saying plainly:

- **Your wage rate is not your billing rate.** `Wage` is what you pay. A job
  rate is what you charge. A helper paid ₹600/day might be billed at ₹900/day.
  They must be separate fields, or your margin disappears into the data model.
  The permission half of this is **already settled**: `canViewWages` is false
  for `Role.user`, so a normal user billing ₹900/day cannot see the ₹600/day
  behind it. Only the modelling is still open.
- **`AttendanceStatus` already carries the quantity billing needs.** The
  `workedDays` value on each status — present 1.0, half day 0.5, double shift
  2.0, absent 0.0 — is exactly the number to put on an invoice line. That is
  not an accident: the enum was designed so calculators read values off it
  instead of hard-coding status names, and billing can be a third consumer of
  the same contract. Note that `holiday` and `weeklyOff` both return
  `workedDays: 0.0`, so a holiday is **not** billable to the client by default.
  Our guess is that this is what you want; if you bill clients for declared
  holidays on a contract, say so, because that is a real rule change.
- **Only days marked after the selector ships can be billed.** Every
  attendance record written before the Today screen offers a job selector will
  have `jobId == null` and cannot be attributed to a client. The field being
  reserved protects you from a *migration*; it does not retroactively fill in
  history. So if job work is likely, the selector is the next thing to pull
  forward — not the field.

### 3.4 Where billing and the supplier ledger overlap

| Thing | Billing (customers) | Feature 3 (suppliers) | Share it? |
| --- | --- | --- | --- |
| Party + entries engine | yes | yes | **Yes — same engine** |
| Party list screen | yes | yes | Yes, with different labels |
| Statement PDF ("you owe me ₹X") | yes | yes | **Yes — same renderer** |
| Payment entry screen | receipts in | payments out | Yes — and `directionFor` already handles the flip |
| Document creation + numbering | **yes, you create it** | no, you only record theirs | **No** |
| GST tax computation | output tax, you charge it | input tax, you claim it | Partly |
| Item master | yes | maybe (what you buy) | Possibly |

The shareable parts are substantial. **The parties, entries, statements and
payment screens should be built once.** If billing is built as its own silo
with its own customer table, you will end up with two balance engines that
disagree — and the whole point of the existing `LedgerParty` design is to
prevent that.

Practical note on sequencing: several agents are writing code in this repo at
once, and roles are landing in parallel right now. The shared files are
`lib/src/core/enums.dart`, `lib/src/models/ledger.dart`,
`lib/src/repositories/repositories.dart`, `firestore.rules` and
`firestore.indexes.json`. Every change proposed in section 3 touches at least
one of them. Those edits need sequencing, not three people editing at once.

### 3.5 Where billing touches the new roles work

Roles have just landed. This section is written against the code as it stands,
not against a plan.

#### What is already decided, and therefore not Fork 6's business

`lib/src/core/roles.dart` holds a `Role` enum with one getter per permission.
Its own doc comment says the matrix "was settled with the owner. It is a
product decision, not a default to be tuned in code." Four of those getters
already constrain billing, whatever Fork 6 says:

| Capability | `admin` | `user` | What it means for billing |
| --- | --- | --- | --- |
| `canCreateBills` | true | **false** | Present and reserved. Nothing reads it yet. The code comment says the intent is for normal users to raise bills, and that it is `false` only until real screens exist to review the permission against. |
| `canViewWages` | true | **false** | **The cost-price question is already answered.** A normal user cannot see a worker's ₹600/day rate. So for job-work billing (Reading E) they would bill ₹900/day without seeing the cost. That is settled; Fork 6 does not need to reopen it. |
| `canViewLedger` | true | **true** | A normal user can already see balances. So "Sharma Traders owes ₹22,000" is visible to them. |
| `canRecordLedgerEntries` | true | **false** | **This one conflicts with billing. See below.** |

Two more facts from the roles code that billing should build on rather than
reinvent:

- **`Session.actor` now falls back name → email → uid.** That is the right
  string to stamp on an invoice's `createdBy`. Stamp the string, not a
  reference to the user document, because —
- **Membership is the permission, and removing a user deletes their
  document.** `AppUser`'s doc comment is explicit about it. So an invoice must
  never hold a live pointer to a user record that can vanish; it holds the
  audit string, exactly the way `AttendanceEntry.markedBy` already does.

#### The conflict we cannot resolve for you

This is the most important thing in this section, and it is a genuine
contradiction between two things both already in the code.

Section 3.2 recommends that **issuing an invoice posts a ledger entry**, and
that **recording a customer's payment posts a ledger entry**. That is how
balances stay correct.

But `canRecordLedgerEntries` is **`false`** for `Role.user`, with this
reasoning in the code: *"Writing to the ledger is handing out or taking in
cash."*

So `canCreateBills: true` together with `canRecordLedgerEntries: false` is not
a coherent pair. A normal user who may raise a bill would be:

- allowed to create the invoice document, but
- **not** allowed to write the ledger entry the invoice must post, which means
  the customer's balance would not move, which means the invoice exists and the
  money is not owed — the exact drift the `refType`/`refId` link exists to
  prevent; and
- **not** allowed to record the payment when the customer pays.

There are three honest ways out, and they are a real decision, not a detail:

| Way out | What it means |
| --- | --- |
| **Billing posts its own entries under `canCreateBills`** | Issuing a bill is treated as a billing action, not a ledger action. `canRecordLedgerEntries` keeps meaning "advances, fines, deductions, worker payouts" — cash out of a drawer. Needs the getter's doc comment narrowed to say so, or it reads as a loophole. |
| **Split into `canCreateBills` and `canReceivePayments`** | A normal user raises bills; only an admin records money coming in. Honest, and matches the "handing out or taking in cash" reasoning exactly. Costs one more capability. |
| **A normal user can only draft** | Admin issues, so admin posts. No conflict at all, because nothing a normal user does touches a balance. Cheapest to reason about, slowest for the normal user. |

We are **not** picking one. The first is probably what was intended, but
"probably intended" is how a permission nobody reviewed gets shipped. This is
Fork 6.

#### And a warning about the security rules

`AppUser`'s doc comment says `bizId == uid` has ended, and in Dart it has:
`AppUser.bizId` is a stored field. But **`firestore.rules` has not caught up
yet.** As of this writing it still contains only:

```
function isOwner(bizId) {
  return request.auth != null && request.auth.uid == bizId;
}
```

with no match block for a `users` collection and no reference to a role
anywhere. A second user has a different uid, so under the rules as deployed
today a normal user cannot read or write anything in the business at all.

The consequence for billing: **until the rules are restructured, every billing
permission is client-side only.** A client-side-only permission is a UI
courtesy, not a control — it stops an honest mistake, not a determined person
with the password. That may be perfectly fine for a small business where the
normal user is a trusted employee, but it should be a decision you make
knowingly, not one you discover.

Our recommendation: billing should not rely on `canCreateBills` for anything
with legal weight — issuing, voiding, credit-noting — until the rules enforce
it server-side. Until then, keep those three with the admin regardless of what
Fork 6 says about drafting.

---

## 4. The decision forks

Seven questions. These are the ones whose answers change the **data model** —
not matters of taste that can be changed later. Ordered by how much the answer
changes the build.

---

### Fork 1 — Who are you billing? *(biggest impact)* — ✅ RESOLVED (2026-10-10): 1a

**The owner's client has confirmed. Sales billing to customers is happening.**
This is no longer a guess and no longer conditional on anything. See section
10, decision 1.

| Option | Consequence for scope |
| --- | --- |
| **1a. Customers** — you sell, they owe you money | **This is the confirmed answer.** Full feature. New `customer` party type, numbering, bills, PDF. The largest of the four — and it is the one being built. |
| ~~1b. Suppliers~~ | Not the answer. Suppliers remain feature 3, unchanged, and billing is additional to it, not a replacement for it. |
| ~~1c. Workers~~ | Not the answer. |
| ~~1d. Both customers and suppliers~~ | Not what was confirmed, though nothing here prevents extending the same engine to suppliers later — see decision 2 on symmetric GST treatment, which already does this for purchase bills. |

---

### Fork 2 — Is a bill a *document* or just a *ledger line*? — ✅ RESOLVED (2026-10-10): 2b

**This is resolved to 2b, as a consequence of the six locked decisions, not
as a separate question the owner was asked in these words.** A bill that
carries a GSTIN field, a structured payment mode, a void-with-reason
mechanism, and — per the latest clarification — its own line items and a
bill-level discount, is a document with an identity, not an unlabelled
ledger note. The tech-lead pass is building exactly this: a `Bill` model
with a `lineItems` list and a nullable discount, not a single typed amount.
See section 10, decisions 1–6, and the addendum on line items and discount.

| Option | Consequence for scope |
| --- | --- |
| ~~2a. Ledger line only~~ | Not the answer. A plain ledger note has no bill number, no line items and nothing to void — none of which fit the decisions below. |
| **2b. Full invoice document** — numbered, line items, printable, shareable | **This is the confirmed shape.** Brings in numbering (2.2 — still open, see Fork 5), GST as a reference field only (2.10, narrowed — see decision 2), PDF (2.16) and line items + discount (see the addendum below). Draft/issue states are explicitly **not** part of this — decision 5 says bills post immediately, with no draft step. |
| ~~2c. Both~~ | Not the answer. |

**What is still evidence, not confirmed, from the reference screenshots
(2026-10-10 original note, kept for the record):** numbered bills ("Bill
#337") as something you tap into and come back to pointed toward 2b before
it was confirmed. See section 9.3 for what that evidence did and did not
tell us at the time — it is superseded now by the decision above, but kept
so the reasoning trail is not lost.

---

### Fork 3 — What is your GST position? — ✅ RESOLVED (2026-10-10), partially: the *build* question, not the *legal* one

**The owner answered what the GST field should do, not what their GST
registration status is.** Those are two different questions, and only the
first one is closed. Read this carefully — see decision 2 and the
compliance-gap note in section 10.

| Option | Consequence for scope |
| --- | --- |
| **3a. Not registered** | Not confirmed either way. See the note below. |
| **3b. Registered, composition scheme** | Not confirmed either way. |
| ~~3c. Registered, regular, one state and mostly one tax rate~~ | **Explicitly ruled out.** No tax-rate-per-line, no CGST/SGST split is being built. |
| ~~3d. Registered, regular, multiple rates and inter-state sales~~ | **Explicitly ruled out.** No HSN/SAC, no place of supply, no IGST logic is being built. |
| **New — "reference field only"** (not one of the original four) | **This is what was actually decided.** A GSTIN field and a tax-amount field appear on a bill, for record-keeping. Nothing is computed from them: no rate engine, no HSN, no CGST/SGST/IGST split, no place-of-supply logic. Present symmetrically on a sales bill to a customer **and** a purchase bill recorded from a supplier. |

**Why this is only half-closed.** Closing the tax-*engine* question (no
rate math, ever, in this build) does not answer whether the owner is
actually GST-registered — and if they are, a bill with a manually-typed tax
amount and no Rule 46 fields (HSN, place of supply, CGST/SGST split) is
**not a valid tax invoice**. This was asked directly as question 2 in
section 9's question list and was **not** answered this round. It must be
revisited with the owner — and ideally their CA — before the app is used
to issue real tax invoices, if the business is GST-registered. See section
10 for the full statement of this gap; do not treat Fork 3 as fully closed
anywhere else in this document.

---

### Fork 4 — Where do the amounts on a bill come from?

| Option | Consequence for scope |
| --- | --- |
| **4a. Typed free-hand each time** | Nothing to build beyond the invoice form. Fastest to ship, slowest to use daily. |
| **4b. From a saved item/service list with rates** | Adds an `Item` model and a manage-items screen. Enables sales-by-item reports later. |
| **4c. From attendance days (job work)** | The `jobId` field is already reserved on `AttendanceEntry`, so the migration risk is gone. Still the most expensive option: needs a `Job` model, job-level billing rates separate from worker wages, a job selector on the Today screen, and a new Firestore index. **Only days marked after that selector ships can be billed.** |
| **4d. A fixed amount repeating monthly (contracts, AMC, rent)** | Adds a recurring profile and a "generate this month's bills" button. Cannot be truly automatic without a server. |

---

### Fork 5 — How many devices will create bills, and must numbers be gapless? — ⚠️ STILL OPEN (2026-10-10)

**This is the one fork from this round that was NOT answered.** It must not
be allowed to look resolved. Everything else closed in this round — this did
not. See section 10 for why this matters more now, not less: decision 5
confirms a normal user posts bills directly (not just an admin), which is
exactly the "second device" risk this fork was written to catch.

| Option | Consequence for scope |
| --- | --- |
| **5a. One device only** | Simple local counter. Free. But if you ever add a second device, duplicate numbers appear **silently** — we will not be able to warn you. This is now **riskier**, not safer, than when this fork was first written — a normal user can now post a bill from their own device, which is a second device by definition. |
| **5b. Several devices, and numbers must be gapless** | The number is claimed from the server when you issue. **Means you must be online to issue a bill** — bad at a shop counter. |
| **5c. Several devices, and a per-device prefix is acceptable** | Works fully offline, never collides (`A-045`, `B-045`). Whether this satisfies the "consecutive series" rule is a question for your CA, not for us. |
| **5d. No numbering needed at all** | No longer available — decision 1/2 above confirm a bill is a document (Fork 2 = 2b), which needs a number. |

**What is actually being built right now, as a stopgap, flagged as
provisional.** The parallel tech-lead pass is implementing the simplest
safe-for-one-device option — a plain sequential counter, closest to 5a —
explicitly **not** claimed to be GST-legal as built. It has not been
through financial-year reset logic, multi-device conflict handling, or any
of the Rule 46 numbering requirements in section 2.2. This is a real
compliance gap, not a cosmetic one, and it sits on top of the still-open
registration question from Fork 3. **Both gaps must be closed with the
owner — and ideally their CA — before this app is used to issue a real tax
invoice**, if the business turns out to be GST-registered.

---

### Fork 6 — What may a normal user do with a bill? *(new — roles have just landed)* — ✅ RESOLVED (2026-10-10): close to 6c, and the `canCreateBills`/`canRecordLedgerEntries` contradiction is now resolved

**The contradiction flagged below, between `canCreateBills` and
`canRecordLedgerEntries`, is resolved.** Bills and payments post immediately
behind a confirm dialog — there is no draft/review step. Combined with
`canCreateBills` already being the owner's settled design for a normal user
(see decision 5 in section 10), a normal user creates and posts bills and
payments on customer/supplier accounts directly, the same as an admin, with
one exception: **voiding is admin-only** (see decision 6 — and note that
decision is a *derived* one, not something the owner was asked in these
words).

The resolution: `canRecordLedgerEntries` now governs **only** the
pre-existing worker-ledger entries — advance, fine, deduction — unchanged,
admin-only, exactly as before. Billing entries on customer/supplier accounts
(bills, payments, credit notes) are governed by `canCreateBills` instead,
which is true for a normal user. These are two different capabilities
covering two different kinds of entry; neither one is "wrong" any more, and
the "handing out or taking in cash" reasoning behind `canRecordLedgerEntries`
still applies, narrowed to the worker-ledger case it was written for. This
split is being implemented in `lib/src/core/roles.dart` by the parallel
tech-lead pass — the decision is recorded here; the exact code shape is
theirs to land.

Admin does everything; that part is settled. Two other things are already
settled in `roles.dart` and are **not** being reopened here: a normal user
**cannot see wage rates** (`canViewWages` is false), and a normal user
**can see ledger balances** (`canViewLedger` is true).

*(Original framing, kept for the record — the contradiction below is the one
just resolved above.)* What was genuinely open was the one pair the code
contradicted itself on: a normal user is meant to raise bills
(`canCreateBills`), but may not write to the ledger (`canRecordLedgerEntries`
is false) — and issuing a bill posts a ledger entry. See 3.5.

| Option | Consequence for scope |
| --- | --- |
| ~~6a. Draft only.~~ | Not the answer. Decision 5 explicitly rules out a draft/review step — bills post immediately behind a confirm dialog. |
| ~~6b. Create and issue, but not record payments.~~ | Not the answer. Decision 5 says "bills **and payments**" post directly — a normal user is not blocked from recording a payment. |
| **6c. Create, issue and take payments; still cannot void or credit-note.** | **Closest confirmed answer for voiding** — see decision 6: voiding is admin-only. Note: the owner's answer did not separately address credit notes by name. This document treats a credit note as a billing entry on a party account like a bill or payment (postable by a normal user), but flags that as a reading, not a line the owner confirmed word for word — worth a one-line confirmation before relying on it. |
| ~~6d. Full billing rights, including void.~~ | Not the answer. Decision 6 keeps voiding admin-only, matching the existing payroll-unlock precedent (`lockedAt`/`lockedBy`/`unlock`). |

**New evidence (2026-10-10).** The reference screenshots show "New bill" and
"Add payment" as single-tap actions with no visible approval step — the bill
or payment appears, fully formed, the moment the FAB is tapped. This does
**not** resolve this fork — the reference is a single-user app and says
nothing about a second role — but it is one data point worth weighing: if the
owner wants their staff's screen to *feel* like this reference, a hard
draft-only stop (**6a**) sits uneasily against that feel, because a normal
user's bill would visibly not be "done" the way every bill in this reference
is. That tilts the field slightly away from 6a, without settling it. See
section 9.5.

Two technical notes attach whichever you pick:

- `firestore.rules` still grants access only when `request.auth.uid == bizId`,
  with no `users` match block and no role check. Dart has moved past that;
  the rules have not. Until they do, none of 6a–6d is enforceable on the
  server — see 3.5.
- If you pick 6c or 6d, Fork 5 ("one device") needs re-answering, because two
  people issuing bills usually means two phones.

---

### Fork 7 — Does billing touch stock?

| Option | Consequence for scope |
| --- | --- |
| **7a. No stock at all** | **Recommended for Phase 1.** Nothing extra. Invoices are documents, not inventory movements. |
| **7b. Quantity tracking only** | Needs a stock number per item, decremented on issue — and **purchase entry to increment it**, which pulls in feature 3. Half-tracked stock is worse than none, because the number is always wrong and you stop trusting it. |
| **7c. Full inventory** — valuation, batches, negative-stock blocking | A product of its own, comparable in size to all three current features combined. Not a Phase 1 item under any answer above. |

---

## 5. A recommended minimal Phase 1

**This is a recommendation, and it is conditional.** It assumes the answers we
would guess: Fork 1a (customers), 2b (real invoice documents), 3c (registered,
single state, mostly one rate), 4a+4b (free text plus a growing item list), 5a
(one device), 6b (normal user may create and issue but not void), 7a (no
stock). **If any of those guesses is wrong, this plan changes.**

### Does the ledger fix change the recommendation?

**It does not change which Phase 1 we recommend, but it does change the
alternative, and you should know that before you answer Fork 2.**

Before the fix, Fork 2a — "ledger line only, no invoice document" — was cheap
but dishonest to recommend: a negative balance needed a human to interpret,
because the code and the doc comment disagreed about what a supplier's sign
meant. Now the convention is written once and holds everywhere, so 2a is a
real option: "Sharma Traders owes you ₹22,000" is computed, not interpreted.

That makes the gap between 2a and 2b wider in your favour. If what you actually
need is *to know who owes you money*, and the printed bill is something you
already do on a paper book, **2a is now a genuinely defensible Phase 1 that
ships in about a week** — and 2b can follow once you have used 2a for a month
and know what the bill needs to say. We still recommend 2b if you need to hand
customers a document that stands up to a tax officer, because the legal items
(numbering, no-deletion, Rule 46 fields) are the expensive ones to retrofit.

One honest caveat on the cheap path: **going 2a first and 2b later does not let
you re-issue history as proper invoices.** The ledger lines you create in month
one will never become numbered tax invoices. So 2a-then-2b is fine if the paper
book is doing the legal job in the meantime, and not fine if you need compliant
documents from day one.

### What Phase 1 (2b) would contain

| # | Item | Why it is in Phase 1 |
| --- | --- | --- |
| 1 | `customer` added to `LedgerPartyType`, with the new entry types from 3.1, and `directionFor` extended **by hand** | Everything else sits on this. `forParty` will fail to compile until it is done; `directionFor` will not, so it needs the test in 3.1. |
| 2 | Customer list: name, phone, address, GSTIN, state, short `code`. Archive, never delete — in `firestore.rules` as well as Dart. | Follows the `Worker` precedent exactly, including its `allow delete: if false`. |
| 3 | Opening balance as a dated **entry**, not a field | Without it, day-one balances are wrong and you stop trusting the app. |
| 4 | Invoice: draft → issue, line items, line discount, one tax rate per line, round-off | The core. Draft/issue is what makes "no silent deletion" enforceable. |
| 5 | Numbering: `FY/0001`, local counter, one device, resets 1 April | Legal requirement, and cheapest correct version. |
| 6 | Issue posts one ledger entry with `refType: 'invoice'` inside a transaction | Keeps balances and invoices from drifting apart. |
| 7 | Payments: cash / UPI / bank / cheque, against the customer's balance (not per-invoice) | Matches how customers actually pay — round amounts, on account. |
| 8 | Cancel an issued invoice (reversing entry, number stays void). **Deletion of an issued invoice refused in Dart and in `firestore.rules`.** | Legal. See 2.6 — the rules currently still allow the delete. |
| 9 | New collections added to `firestore.rules`, new queries added to `firestore.indexes.json` | Not optional. The rules deny any collection not listed by name. |
| 10 | A4 PDF with all Rule 46 fields, plus WhatsApp share | The packages are already in `pubspec.yaml`. |
| 11 | Two screens: "who owes me money" and one customer's statement | The two things you will actually open every day. |
| 12 | Whatever Fork 6 decides, enforced in the UI — and the `canCreateBills` / `canRecordLedgerEntries` conflict in 3.5 resolved in code before the first bill is issued | A bill that cannot post its ledger entry is worse than no bill. Also: documented as client-side-only until the rules support multiple users. |

### Explicitly **not** in Phase 1

| Left out | Why |
| --- | --- |
| Credit notes as documents | The ledger credit entry covers the arithmetic (once made party-aware, see 2.5). The printable document can wait — unless returns are common in your business, in which case move it in. |
| Per-invoice payment allocation | Ledger-only is enough to answer "what do they owe me". Allocation can be added later without changing stored data, if we use FIFO. |
| Quotations | Cheap **after** invoices exist. Pointless before. |
| Recurring billing | Needs invoices working first. |
| Stock | See Fork 7. |
| Multiple tax rates, HSN codes, inter-state IGST | In only if you answer Fork 3d. |
| Job-work billing from attendance | Phase 2. The `jobId` field is already reserved, so this is no longer urgent — **but the job selector on the Today screen is, if Fork 4c is likely**, because unmarked history can never be billed. |
| Moving `LedgerEntry.amount` from `double` to integer paise | Right thing to do; it is a change to a shared model with existing data behind it, so it needs its own sequencing conversation. Flagged, not forgotten. |
| Thermal printer | Different technology from PDF. In only if you have one. |
| Multi-currency | Almost certainly never. |

### The reasoning, in one paragraph

Phase 1 is built around the one thing we are confident about: **you want to know
who owes you money, and you want to hand them a bill that stands up.** Every
item above serves that. Everything cut is either a refinement of a flow that
does not exist yet, or a second feature wearing billing's clothes. The ordering
also protects the legal items — numbering, no-deletion, Rule 46 fields are all
in Phase 1, because those are the ones that are expensive to retrofit and have
consequences outside the app. The nice-to-haves are the ones we postponed.

---

## 6. Honest list: law vs preference

Please read this. The first group is not negotiable by us or by you.

### Genuinely legal (assuming you are GST-registered)

| Requirement | Source |
| --- | --- |
| Consecutive, unique-per-financial-year serial number, ≤16 characters | Rule 46, CGST Rules |
| All the Rule 46 fields: your GSTIN, customer GSTIN, HSN/SAC, taxable value, tax rate and amount, place of supply | Rule 46 |
| Correct CGST+SGST vs IGST split based on place of supply | GST Acts |
| An issued invoice is not deleted — it is cancelled or credit-noted | Record-keeping; Section 34 for credit notes |
| A composition dealer issues a **bill of supply** and does **not** collect GST, and must print the prescribed declaration | Section 10 + Rule 49 |
| An unregistered person must **not** charge GST at all | GST Acts |
| Credit notes must be declared in returns by the deadline (broadly 30 November after the FY end, or the annual return, whichever is earlier) | Section 34 |
| Records kept for the statutory retention period (commonly cited as 72 months from the annual return due date) | Section 36 |

**Caveat, stated plainly:** these are the rules as we understand them, and the
shape of them has been stable. But thresholds and deadlines in GST change by
amendment regularly — the e-invoicing turnover threshold alone has been
lowered several times.

**Four of these are questions for your accountant, not for us.** We can build
either answer; we cannot tell you which is correct for your business:

1. Does a **per-device prefix** (`A-045`, `B-045`, Fork 5c) satisfy the
   "consecutive serial number" requirement?
2. For an invoice **dated 31 March but issued 2 April**, which financial year's
   number series applies?
3. Is a **later cash discount** (not shown on the invoice face) deductible from
   taxable value in your case? (2.7)
4. Are you **over the e-invoicing turnover threshold**? If yes, invoicing needs
   government IRP integration and is out of scope for this app as designed.

Please confirm those with your CA before we build the invoice template. We
would rather ask twice than print a non-compliant bill a thousand times.

### Strongly recommended, but not law

- Draft vs issued as a hard state change (it is what makes the legal rules enforceable)
- Storing money as integer paise rather than floating point (the ledger still uses `double`)
- Rounding once, at the total, and showing the round-off line
- Opening balances as entries rather than a field
- Archiving customers instead of deleting them
- An edit log, following the `editedBy` / `editCount` pattern in
  `AttendanceEntry` plus an append-only log collection like `attendance_log`
- A test pinning every `(entryType, partyType)` direction pair, because the
  compiler will not catch a wrong one (3.1)
- Enforcing billing permissions in the security rules, not only in the UI (3.5)

### Genuine nice-to-haves

- WhatsApp sharing (very useful, not required)
- Item master (speed, not correctness)
- Ageing reports
- Quotations
- Recurring billing
- Stock tracking
- Logo and signature on the PDF
- Multi-currency (almost certainly not needed)

---

## 7. Every assumption we made, in one place

Flagged so you can knock any of them down.

| # | Assumption | Confidence |
| --- | --- | --- |
| 1 | "Billing" means invoicing **customers** (Reading A) | **Guess.** The truncated text gives no evidence. |
| 2 | India, rupees, GST may apply | High — from your earlier description |
| 3 | You are GST-registered | **Low confidence.** Many small businesses are below the threshold. |
| 4 | One device issues bills | **Assumed by default, and now weaker.** Roles have landed; two users usually means two devices. Load-bearing — please confirm. |
| 5 | No stock tracking needed in Phase 1 | Medium |
| 6 | No multi-currency, ever | High |
| 7 | Line-level discounts are enough | Medium |
| 8 | Payments recorded against the customer, not per invoice | Medium — based on how customers usually pay |
| 9 | A4 PDF, not a thermal printer | Medium |
| 10 | A positive balance means the party owes the business | **No longer an assumption. Settled in code** — `LedgerDirection`, `LedgerParty.balance` and `LedgerEntryType.directionFor` all state it, and `directionFor` implements it. |
| 11 | Billing reuses the existing ledger rather than a new balance engine | High — the engine was clearly designed for this |
| 12 | Job-work billing is not what you meant | **Still a guess.** The cost of being wrong has dropped a lot (`jobId` is reserved), but the job selector and job rates are still unbuilt. |
| 13 | A normal user who can create bills should **not** be able to void an issued invoice | **Guess, and a new one.** This is Fork 6. We have not assumed it in any plan above. (Cost prices are not a guess — `canViewWages` already answers that.) |
| 14 | Holidays and weekly offs are **not** billable to a job-work client | **Guess,** but it matches what `AttendanceStatus.workedDays` already returns (0.0). Say so if your contracts bill them. |
| 15 | `canCreateBills` was meant to let a normal user post the bill's own ledger entry, despite `canRecordLedgerEntries` being false | **Guess, and the one we are least willing to act on.** It is the likeliest reading of the code comments, and it is still only a reading. See 3.5. |

---

## 8. What we need from you

Answer **Fork 1 through Fork 7** in section 4. Seven answers.

If you only have time for two, answer **Fork 1** and **Fork 2** — those two
alone decide whether this feature is a week of work or two months.

Two notes on ordering, now that the ledger fix and the `jobId` reservation have
landed:

- **Fork 2 is the one that changed.** Option 2a (ledger line only) is cheaper
  and more honest than it was a revision ago, because a balance now means one
  unambiguous thing. If "know who owes me money" is the real need, say so and
  we can ship in about a week.
- **Fork 4c no longer has a deadline, but it still has a cost.** The attendance
  field is reserved. What is still missing is the job selector — and days marked
  before it ships can never be billed to a client. So if job work is even
  possible, it is worth saying now, before another month of attendance is
  recorded without a job against it.

And please answer **Fork 6** alongside Fork 5. Roles have just landed, and
"what may a normal user do with a bill" is the one new decision this revision
adds. We have deliberately not answered it for you — and there is a real
contradiction in the code waiting on your answer: a normal user is meant to
raise bills but is not allowed to write to the ledger, which is what raising a
bill does. Section 3.5 sets it out. It needs a decision before the first bill
is issued, not after.

---

## 9. A concrete reference: screenshots from another app (2026-10-10)

The owner sent four screenshots of another small-business app, showing the
exact UX shape they are pointing at for customer billing. **This does not
decide Fork 1.** Whether sales billing to customers is happening at all is
still unconfirmed — the owner is waiting on a conversation with their client.
What follows is a precise record of the reference, so that whenever Fork 1 is
answered "yes", the rest of this document already knows what the owner liked.

**A note on names in this section.** One screenshot shows a real contact's
name and phone number. Neither appears anywhere below. Every party name,
amount-to-name pairing and bill note quoted here either reuses this
document's existing fictional example ("Sharma Traders") or is clearly marked
as a paraphrase with invented names. Rupee amounts are taken directly from the
screenshots — amounts are not identifying.

### 9.1 The four screens, mapped to what exists

Status key, same meaning throughout: **(a)** already fully supported by
existing data/code, just needs a screen or a label; **(b)** a small,
clearly-scoped gap — an additive field or a UI-only change; **(c)** requires
new data model work.

**Screen 1 — party list / receivables dashboard**

| Element shown | Maps to | Status | Note |
| --- | --- | --- | --- |
| "Total receivable" card: ₹36,350, "1 party · 1 with dues" | No existing equivalent | **(c)** new work, but cheap | `LedgerAccountsScreen` today has no summary banner — just a Workers/Suppliers segmented control and a plain list (`lib/src/ui/ledger/ledger_accounts_screen.dart`). The rollup is a read-only aggregate over `LedgerParty.balance`, which already exists and is already correctly signed. No new field needed — only a new query/provider and a new widget. |
| Search "party or phone" | `LedgerParty.name` exists; **no `phone` field** | **(b)** small gap | `lib/src/models/ledger.dart` — `LedgerParty` has `id`, `partyType`, `name`, `balance`, `linkedWorkerId`, `updatedAt`. No phone. Needs one additive field. Filtering itself is a client-side list filter, same shape the list already uses. |
| Party row: name / phone / amount due | name + balance exist; phone doesn't | **(b)** same gap as above | |
| Add FAB | Exact existing pattern | **(a)** already built | `LedgerAccountsScreen._addSupplier()` is already a name-entry dialog that creates a party. A customer version is the same dialog, plus the phone field above. |

**Screen 2 — party detail: three tabs and a summary strip**

| Element shown | Maps to | Status | Note |
| --- | --- | --- | --- |
| Tabs "Bills (N)" / "Deposits (N)" / "Ledger" | Entries already carry `type`; `LedgerEntryType.forParty` already partitions by type | **(b)** UI gap, not a data gap | Today `LedgerScreen` (`lib/src/ui/ledger/ledger_screen.dart`) is one merged statement list with no tabs. Splitting it into three tabs is a client-side filter of what `watchEntries` / `statementProvider` already return, grouped by `entry.type`. No schema change. |
| Summary strip "Billed / Received / Due" | **Already computed today, under different words** | **(a)** fully supported, already built | `Statement.totalDebits`, `Statement.totalCredits` and `Statement.closingBalance` (`lib/src/providers/ledger_providers.dart`) are exactly "Billed" / "Received" / "Due" for a customer, and `_BalanceHeader` in `ledger_screen.dart` already renders them today, labelled "Total out" / "Total in" / the balance. This is concrete, not inferred: the statement engine already produces these three numbers. Only the label text changes once a `customer` vocabulary exists — see 9.1's note on `LedgerVocabulary` below. |
| Share / call / overflow icons | `share_plus` already a dependency | **(a)** / small UI | Share-as-PDF-or-text is already discussed in 2.16. A `tel:` call launch is new but trivial, not a data question. |

**Screen 3 — Deposits tab**

| Element shown | Maps to | Status | Note |
| --- | --- | --- | --- |
| Amount, date, mode (UPI / Cash), short note | `LedgerEntry.amount`, `.date`, `.note` exist; **no structured mode field** | **(b)** small, clearly-scoped gap | See 9.2 for the recommendation, not just the observation. |
| FAB "Add payment" | Exact existing pattern | **(a)** already built | Matches `LedgerScreen`'s existing "Add entry" FAB, gated on `role.canRecordLedgerEntries` today — see 9.5 for how that gate interacts with this reference. |

**Screen 4 — Bills tab**

| Element shown | Maps to | Status | Note |
| --- | --- | --- | --- |
| "Bill #337" etc. — a persistent, numbered, tappable identity | No existing equivalent — this is an invoice document, not a ledger note | **(c)** requires new data model work | This is Fork 2 territory exactly. See 9.3. |
| Date and short reference note under each bill | `LedgerEntry.note` already exists | **(a)**, with one open question | See 9.6 on the "Bn" convention. |
| FAB "New bill" | `canCreateBills`, reserved and currently `false` for a normal user | gates on Fork 6 | See 9.5. |

**Screen 1 again, as the "Ledger" tab — merged statement**

| Element shown | Maps to | Status | Note |
| --- | --- | --- | --- |
| Particulars / Debit / Credit / Balance, bills and payments merged chronologically | Exactly `Statement` / `StatementLine`, already built | **(a)** fully supported by the data model | This is precisely what `LedgerScreen` already renders for workers and suppliers today — a single list, oldest-first internally, newest-first on screen, with a running balance. The column layout is a relabel, not new logic. See 9.4 for the direction/sign question this screen settles. |
| Share icon appears only on this tab | New UI, not new data | **(a)**/(b) | Cheap: the existing statement already has everything a shareable PDF needs (2.16 already assumed this). |

One implementation detail this reference surfaces that is worth flagging now,
because it is the same shape of risk as `directionFor` in 3.1: `LedgerVocabulary`
(`lib/src/providers/ledger_providers.dart`) decides every label — including
`balanceLabel`, `entriesEmptyMessage`, `debitLabel`/`creditLabel` — off a single
`bool isWorker`, **not** an exhaustive switch over `LedgerPartyType`. Adding
`customer` to the enum will **not** fail to compile here, the way `forParty`
would. It will silently fall through to the `else` branch written for
suppliers ("You owe this supplier", "Add bill or payment") on every customer
screen, unless `LedgerVocabulary` is rewritten as an exhaustive switch by hand
at the same time as `directionFor`. Same caution, different file.

### 9.2 Deposits ≈ `LedgerEntryType.payment` — should mode be a field?

**Recommendation: yes, add a small, additive, nullable `paymentMode` field.**
Not just an observation — here is the reasoning:

1. **The reference treats mode as a fact, not prose.** "UPI" and "Cash" sit in
   a fixed, consistently-formatted position on every deposit row, distinct
   from the free-text note next to it ("anurag 146043", "shop rent"-style
   references). That is a structured field doing a job a sentence cannot do
   reliably.
2. **Section 2.15 of this document already recommended offering Cash / UPI /
   Bank transfer / Cheque / Card / Other as payment modes**, for the cheque-
   bounce problem. This reference is direct, concrete confirmation that mode
   is a real requirement the owner is used to seeing — not a hypothetical we
   invented. The groundwork is already written; this is the signal to
   formalise it as a field rather than leave it as a someday.
3. **Mode and note answer different questions.** Mode answers "how did the
   money move" (useful for reconciling against a bank statement: "how much
   did I receive by UPI this month"). Note answers "what was this for, or
   what is the reference" (a transaction id, a reason). Collapsing both into
   one free-text `note` field, the way `LedgerEntry` does today, loses the
   ability to total or filter by mode — which is the single most common
   reason a shop owner actually looks at payment mode.
4. **The cost is genuinely small and the risk is near zero.** `LedgerEntry`
   already takes new nullable fields cheaply — `refType`/`refId` is the
   existing precedent. A nullable `paymentMode` field, meaningful only for
   `payment`-type entries and left `null` for advances, fines, deductions and
   bills, is additive: no migration, nothing breaks for workers or suppliers
   who never set it.

If the owner would rather keep this simple and type the mode into the note
("Cash", "UPI" as the first word), that is a legitimate cheaper choice — but
it gives up the reconciliation report this screen is clearly built around, and
it is the kind of thing that is annoying to retrofit once hundreds of notes
exist in free-text form with no fixed vocabulary. Our recommendation stands:
take the field now, while it costs one line.

### 9.3 Why the Ledger tab is strong evidence for Fork 2 = 2b

A bill in this reference is not a line in a longer list with a note attached —
it is a named, numbered thing you tap, and land on its own row, in its own
tab, with its own detail. "Bill #337" is an identity you return to, the same
way you'd return to a specific WhatsApp message. Fork 2a ("Sharma Traders,
₹10,620, 7 Oct" with a note, no printable bill, as described in section 1 and
Fork 2) has nothing to tap into and nothing to number this way — a ledger line
under 2a is read, not opened.

So this reference is real evidence of a document, not a note. **It is
evidence of what the owner likes the shape of — it is not, by itself, a
decision that GST fields, legal numbering (2.2) or draft/issue states (2.1)
are wanted.** Those are Fork 2b's actual cost, not shown by these four
screens. The reference tells us the screens the owner wants to feel like;
Fork 3 (GST position) still has to answer what has to be printed on them. See
9.4 for what the numbering in this reference specifically does and does not
settle.

### 9.4 Numbering observed: plain sequential, not GST-formatted — what that does and doesn't tell us

The bill numbers visible — #335, #336, #337, #338, #339 — are plain running
integers. No prefix, no financial-year marker, no reset. That is real evidence
for **one half** of Fork 5 (does the reference app's owner's numbering satisfy
GST Rule 46's "consecutive, unique per financial year" requirement? No — not
in this form) and **tells us nothing** about this owner's own GST position
(Fork 3).

To be precise about what it does and doesn't settle:

| It tells us | It does not tell us |
| --- | --- |
| Plain sequential numbering, visible and tapped into, is the UX the owner finds natural and likes looking at | Whether this owner is GST-registered (Fork 3) |
| A bill identity the owner wants to see is a short number, not a long reference code | Whether the other app's business is GST-registered, or handles GST elsewhere, outside these four screens |
| Numbers in the reference are not strictly chronological within the list (#338 and #339 appear before #336, #335, #337 in the Bills tab order, though several share the same date) | Whether that app's numbers are auto-assigned or hand-typed — worth asking this owner directly, since it changes what "gapless" even means for their own build |

One more observed detail worth a direct question rather than an assumption:
in the Bills tab, one bill's note field shows the bare digits of its own
number, with no other text — as if the note defaulted to the number, or the
user simply retyped it. If the owner wants the same behaviour (a note that
defaults to something sensible, editable), that is a cheap, worth-naming UI
default; if it's accidental in the reference, it is worth not copying.

### 9.5 "New bill" and roles — does this change our Fork 6 recommendation?

**It confirms the existing uncertainty. It does not resolve it, and it does
not change our refusal to pick for the owner.** What it adds is one new,
genuine data point, already folded into Fork 6's table in section 4: the
reference shows bill and payment creation as a single tap with no visible
draft or approval state. Every bill shown is already "finished" — numbered,
dated, on the list. Nothing in these four screens shows a bill sitting in a
not-yet-issued state, waiting on someone else.

That is weak evidence, because the reference is a single-user app and says
nothing about a second role at all. But it is not nothing: if the owner wants
their staff's screen to feel like this one, a hard **6a** (normal user can
only draft; only an admin issues) means a normal user's "new bill" would
visibly not behave like every bill in this reference — it would sit
unfinished until an admin acts on it. That tilts the field toward **6b** or
**6c** over **6a**, without settling it, and it does not touch the genuine
conflict in 3.5: whichever of 6a–6d is chosen, `canCreateBills: true` paired
with `canRecordLedgerEntries: false` still has to be resolved in code before
the first bill posts a ledger entry.

### 9.6 "Total receivable" — and the case for a symmetric "Total payable"

The dashboard card is a genuinely new concept. Nothing in the app today rolls
balances up across parties — `LedgerAccountsScreen` lists parties one by one,
with no banner above the list (confirmed by reading the file directly: the
body is a `SegmentedButton` plus a `ListView.builder`, nothing else).

Given the app's own stated principle — one ledger engine, two party types,
reusing vocabulary and labels rather than building two silos — the natural
question is whether the owner wants the mirror image for suppliers: a
**"Total payable"** card ("you owe ₹X across N suppliers") on the supplier
tab of the same screen. It costs very little extra once the customer version
exists, because it is the same aggregate query with the sign and the party
type flipped. Worth asking now rather than building one and being asked for
the other in a month.

### 9.7 The "Bn" convention — flagged, not assumed

Several bill notes in the reference follow a pattern like "Bn &lt;name&gt; Ji
&lt;place&gt;" or "Bn &lt;number&gt;(&lt;name&gt; Ji)" — paraphrased here with
invented names, since the originals include the real contact's name. We do
not know what "Bn" means. It may be shorthand for a transport or delivery
reference ("bilty", a common document in goods transport), a running
reference to a sub-party or broker, or something specific to the owner's
trade that has no generic equivalent.

We were told, secondhand and not independently verified by us, that app icons
visible elsewhere on the owner's own phone during this project read "Anurag
Textile" and "Anurag Wholesale" — which would fit "Bn" as a bilty/transport
reference, a convention common in textile trading. **This is a guess relayed
to us, not a confirmed fact.** If "Bn ..." is something the owner writes on
most bills, it is worth its own short, structured field (a transport/reference
field, separate from the general note) rather than being buried in free text
forever. If it is simply shorthand for "bill number" or something ad hoc, it
needs no field at all. Ask directly — see the questions below.

### Six questions for the owner, ready to ask

1. **Is sales billing to customers actually happening?** We are treating this
   reference as a UX pointer only, not a yes. Please confirm once your
   conversation with your client is done, so Fork 1 can be answered and we can
   start building.
2. **Is your business GST-registered?** The bill numbers in this reference
   (#335, #336, #337...) are plain running numbers with no financial-year
   prefix. If you are GST-registered, that format on its own would not be
   enough — the law needs a different shape (2.2), and this reference does not
   show one.
3. **What does "Bn" mean in your bill notes** (as in "Bn [name] Ji [place]")?
   Is it a transport or delivery reference (a bilty) from your trade, or
   something else? If you write it on most bills, we would rather give it its
   own field than leave it buried in free text.
4. **Do you want to total or filter your payments by mode later** — for
   example, "how much did I receive by UPI this month", to check against your
   bank statement? If yes, we should store Cash/UPI/etc. as its own field, not
   just type it into the note.
5. **Do you want a "Total payable" summary for suppliers**, the mirror of the
   "Total receivable" card shown here? Neither exists in the app today, so it
   is cheaper to build both together than to add the second one later.
6. **In the reference app, a bill or payment appears the moment you tap "New
   bill" or "Add payment" — there is no review or approval step shown.** Do you
   want your staff's screen to work the same way, or do you want a check step
   where you look at a bill before it counts? This is Fork 6, and it is the one
   decision in this document we have deliberately not made for you.

---

## 10. Locked decisions (2026-10-10)

**This section is the formal record. It is not a re-derivation of anything
above — the forks in section 4 were already updated in place to point back
here, and that cross-referencing is deliberate: a reader skimming the forks
should see RESOLVED or STILL OPEN without having to come down to this
section first.**

The owner's client has confirmed sales billing to customers is happening.
Six decisions came back from that conversation and the follow-up on it.
Five are the owner's direct answers. One (decision 6, voiding) is **derived**
to match an existing pattern in this app, not something the owner was asked
in these words — it is marked as such, and it is less certain than the other
five. One large question (bill numbering, Fork 5) remains open and is
**not** one of the six — it is listed separately at the end of this section
so it cannot be mistaken for settled.

A tech-lead pass is building the actual contract for this in parallel (a
`customer` party type, a `PaymentMode` enum, a void mechanism, a `Bill`
model with line items). This document records the decisions the contract
must satisfy, not the field names it lands on.

### Decision 1 — Sales billing to customers is happening

**Closes Fork 1.** No longer a guess, no longer conditional on anything.
The owner's client has signed off. Every place in this document that used
to hedge with "if this proceeds" or "pending confirmation" on Fork 1 is
superseded by this line.

**Nothing remains open against this one.**

### Decision 2 — GST is a reference field only, no tax calculation

A GSTIN field and a tax-amount field appear on a bill, for record-keeping.
Both are typed in by hand. Neither is computed from anything, and neither
is validated against the other.

Explicitly **not** built: CGST/SGST/IGST split, HSN/SAC codes, a tax-rate
engine, place-of-supply logic. **Closes Fork 3 at the "just show it" end —
explicitly NOT 3c or 3d.**

Symmetric treatment: the GSTIN and tax-amount fields appear the same way on
**both** a sales bill issued to a customer **and** a purchase bill recorded
from a supplier. Neither side gets a rate engine the other doesn't.

**What remains open against this one — read this carefully.** Closing the
tax-*engine* question (no rate math, ever, in this build) is not the same as
confirming the owner's actual GST registration status. The owner answered
*what the GST field should do*. They did not answer *whether their business
is GST-registered for real* — that was asked directly as question 2 in
section 9's question list, and it was not answered this round. If the
business turns out to be GST-registered, a bill with a hand-typed tax amount
and none of the Rule 46 fields (HSN, place of supply, CGST/SGST split) is
**not a valid tax invoice** — see section 2.10 and section 6's law-vs-
preference table. This is a genuine compliance question, not a nice-to-have,
and it must be asked again, by name, before this app is used to issue real
tax invoices. See the numbering gap below — the two questions compound.

### Decision 3 — Payment mode is a structured field

Cash, UPI, Bank, Cheque — a fixed set, not free text. This closes the small
gap flagged in section 9.2: `LedgerEntry.note` today has no structured mode
field, which means "how much did I receive by UPI this month" cannot be
answered by filtering. A nullable `paymentMode`-shaped field fixes that.

**Nothing remains open against this one**, beyond the ordinary implementation
detail of where exactly the field lives (the tech-lead pass's business, not
this document's).

### Decision 4 — Total payable/receivable = billed − paid − credit notes

The owner's first phrasing ("billed minus paid") omitted credit notes.
Confirmed on follow-up: credit notes reduce the figure, the same way a
payment would. **This is not a new formula.** It is the existing
full-signed-balance convention from section 3.1, restated: the dashboard
figure (section 9.1's "Total receivable", section 9.6's proposed "Total
payable") must be the real running balance — sum of every entry's
`signedAmount`, including credit notes — not "billed minus paid" with
credit notes left out.

**Nothing remains open against this one.**

### Decision 5 — Bills and payments post immediately, no draft step

A bill or a payment posts behind a confirm dialog and takes effect at once.
There is no draft/review state in between.

**Closes Fork 6**, in combination with the role matrix. `canCreateBills` in
`lib/src/core/roles.dart` was already designed, by the owner's own earlier
sign-off recorded in that file's doc comments, to be `true` for a normal
user once billing screens exist to grant it against — this decision is what
finally grants it. Combined with "no draft step", this means: **a normal
user creates and posts bills and payments on customer/supplier accounts
directly, not just an admin.**

The `canCreateBills` / `canRecordLedgerEntries` contradiction flagged in
section 3.5 — a normal user was meant to raise bills but could not write to
the ledger, and raising a bill posts a ledger entry — is resolved as
follows:

- `canRecordLedgerEntries` governs **only** the pre-existing worker-ledger
  entries (advance, fine, deduction). **Unchanged.** Still admin-only.
- Billing entries on customer/supplier accounts (bills, payments, credit
  notes) are governed by `canCreateBills` instead, which is now true for a
  normal user.

The parallel tech-lead pass is implementing exactly this split in
`lib/src/core/roles.dart`. This document records the decision; the code is
theirs.

**One loose end, not a new decision, worth a one-line confirmation:** the
owner's answer covered "bills and payments". It did not separately name
credit notes. This document treats a credit note as a billing entry like
any other (postable by a normal user, the same as a bill or a payment), on
the grounds that decision 6 (voiding) is the only place a line was drawn
between admin and normal-user action — but that is this document's reading,
not a sentence the owner said. Worth confirming before relying on it in a
permission test.

### Decision 6 — No deleting bills or payments once posted; only voiding, and voiding is admin-only

**This decision is derived, and is less certain than the five above. Flag
it for the owner to confirm, do not treat it as equally settled.**

Once a bill or a payment is posted, it cannot be deleted. It can only be
**voided**. Voiding requires a reason and is restricted to `Role.admin`.
This is scoped specifically to bill and payment entries on customer/supplier
accounts.

Why this is a derivation, not a direct answer: the owner was not explicitly
asked "who may void a bill, and must it require a reason". This is matched
to the existing payroll-unlock precedent already built and shipped in this
app — `PayrollResult` locking (`lockedAt` / `lockedBy`) and
`PayrollRepository.unlock`, which already requires a reason and is already
admin-only (see `lib/src/repositories/repositories.dart`,
`Future<void> unlock(... {required String by, required String reason})`).
The reasoning: this app already has exactly one precedent for "an
irreversible-looking action that must still be reversible by someone
accountable, with a reason recorded" and billing's void mechanism is the
same shape of problem. Matching it is the safest default, not a confirmed
instruction.

The **existing** worker-ledger entries (advance, fine, deduction) are
**unchanged** — they keep today's delete behaviour
(`LedgerRepository.deleteEntry`). This is new policy for billing entries
only; nothing about the worker ledger moves.

**What remains open against this one:** whether the owner actually wants
void restricted to admin, and whether they want a reason mandatory every
time, or only above some amount. Ask directly before this ships, the way
every other derived-not-asked item in this document has been flagged.

### Addendum — a bill is itemised, with an optional bill-level discount

Received after the five decisions above, and folded in here because it
changes what "a bill" means structurally, which affects the acceptance
criteria below.

A bill is **not** a single typed amount. It carries **line items** — each
with a description, quantity, rate and a line amount — the same shape as
the item-master discussion in section 2.11. A bill may optionally carry a
**discount**, applied once, at the **bill level**, not per line. The bill's
overall amount is **derived**: sum of line amounts, minus the discount if
any. Nothing is typed directly into a "total" field.

The tech-lead pass is building `Bill.lineItems` (a `BillLineItem` list:
description / quantity / rate / line amount) plus a nullable discount
field on `Bill` itself.

GST/tax-amount is unaffected by this and stays exactly as decision 2
describes: a manually-typed reference field, calculated from nothing —
not from the line items, not from the discount, not from each other.

### What is NOT decided — do not let this get lost

**Bill numbering is still open. This is Fork 5, and it was not answered
this round.** The owner has not confirmed:

- whether bill numbers need to be gapless,
- how a conflict between two devices issuing bills at the same time is
  handled,
- anything about GST-series requirements (financial-year reset, prefix
  format, the ≤16-character rule) — see section 2.2.

The parallel tech-lead pass is building the simplest safe default — a plain
sequential counter — and it is explicitly flagged by that pass as
**provisional and not GST-legal as built**. Do not read the existence of a
working counter as the owner having answered Fork 5. It has not been
through financial-year reset logic or multi-device conflict handling, and
it is closest to Fork 5a ("one device"), which decision 5 above makes
riskier, not safer — a normal user can now post a bill from their own
device, which is a second device by definition.

This compounds with the open half of decision 2: if the owner's business is
GST-registered for real, both the numbering shape **and** the tax fields on
a bill fail Rule 46 as currently planned. **This must be revisited with the
owner — and this is a question for their accountant, not for us — before
the app is used to issue a real tax invoice.** Section 9's question 2 asked
this directly and remains unanswered. Do not let a working, shipped counter
be mistaken for a legally sufficient one.

### Acceptance criteria (QA-testable)

Each statement below is a starting state, an action, and an observable
outcome, following this document's own rule for what counts as acceptance
criteria. They use the app's actual sign convention, stated once more for
clarity: **a positive party balance means the party owes the business; a
negative balance means the business owes the party.**

1. **Sales bill increases what a customer owes.** Given a customer party
   with balance ₹0, when a bill for ₹10,620 is posted to their account, then
   the party's balance becomes **+₹10,620** — the customer now owes the
   business ₹10,620 more.
2. **Purchase bill increases what the business owes a supplier.** Given a
   supplier party with balance ₹0, when a purchase bill for ₹10,620 is
   recorded against their account, then the party's balance becomes
   **−₹10,620** — the business now owes the supplier ₹10,620 more. Note
   that a "bill" entry moves the raw balance in opposite directions for a
   customer versus a supplier, by the design already settled in section
   3.1: both events increase the amount outstanding between the business
   and the party; only the sign differs, because the convention is fixed to
   "positive = owed to the business" and the two parties are owed money in
   opposite directions.
3. **Payment reduces what a customer owes.** Given a customer at
   **+₹10,620**, when a payment of ₹5,000 is recorded against their
   account, then the balance becomes **+₹5,620** — the customer owes
   ₹5,000 less.
4. **Payment reduces what the business owes a supplier.** Given a supplier
   at **−₹10,620**, when a payment of ₹5,000 is recorded against their
   account, then the balance becomes **−₹5,620** — the business owes
   ₹5,000 less. (The balance moves toward zero in both 3 and 4, even though
   it starts from opposite signs.)
5. **Credit note reduces what the business owes a supplier.** Given a
   supplier at **−₹10,620**, when a credit note for ₹1,180 is posted to
   their account, then the balance becomes **−₹9,440** — the business owes
   ₹1,180 less, moving the balance toward zero the same way a payment would
   (decision 4).
6. **Dashboard figure matches the real signed balance.** Given a customer
   with one bill of ₹10,620, one payment of ₹2,000 and one credit note of
   ₹1,180, when the "amount due" figure for that customer is read, then it
   equals exactly **₹7,440** (10,620 − 2,000 − 1,180) — the sum of
   `signedAmount` over every entry, not "billed minus paid" with the credit
   note left out.
7. **Voiding removes the effect but not the record.** Given a posted bill
   of ₹10,620 on a customer account (balance now +₹10,620), when an admin
   voids the bill with a reason, then the party's balance returns to
   **₹0**, the original bill entry is **not deleted**, it remains visible
   in the bill's history marked as voided, and the void reason is visible
   alongside it.
8. **A normal user can post a bill or a payment.** Given a signed-in
   `Role.user` session, when they create a bill on a customer account or
   record a payment on a supplier account and confirm it, then the write
   succeeds immediately — no approval step, no admin required.
9. **A normal user cannot void anything.** Given a signed-in `Role.user`
   session and a previously-posted bill, when they attempt to void it, then
   the action is refused — the control is unavailable or the write is
   rejected. Only `Role.admin` can void a bill or a payment.
10. **A normal user cannot touch an existing worker-advance entry.** Given a
    signed-in `Role.user` session and a posted worker-ledger entry (advance,
    fine or deduction), when they attempt to delete or edit it, then the
    action is refused exactly as it is today — this is unchanged by any
    decision in this section.
11. **GSTIN and tax-amount never block posting.** Given a bill with no
    GSTIN entered and no tax amount entered, when the bill is posted, then
    the post succeeds on both a customer bill and a supplier bill — these
    two fields are optional reference data, never required, never
    validated against each other or against the line items.
12. **A bill's total is the sum of its line items.** Given a bill with
    three line items of ₹2,000, ₹3,500 and ₹1,200 and no discount, when
    the bill is saved, then its total is exactly **₹6,700** — the sum of
    the line amounts, with no separately-typed total field overriding it.
13. **A discount reduces the posted amount, not just the displayed one.**
    Given a bill with line items summing to ₹6,700 and a bill-level
    discount of ₹700, when the bill is posted, then the ledger entry
    recorded against the party is for **₹6,000** — the post-discount
    total — not ₹6,700. The discount is applied once, at the bill level,
    before the amount reaches the ledger.
