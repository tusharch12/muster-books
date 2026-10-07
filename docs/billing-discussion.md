# Billing — discussion document

**Status: nothing is decided.** This document exists to help you decide.

## Why this document exists

Your description of the billing feature arrived cut off. All we received was:

> "billing feature (user can we "

That is not enough to build from. The word "billing" means at least six
different things in a small-business app, and they need **different database
designs**. If we guess wrong, the fix is not a small change — it is a rewrite.

So this document does three things:

1. Lays out every plausible meaning of "billing", so you can point at the right one.
2. Lists the scenarios and edge cases, so we catch the hard ones before coding.
3. Ends with **6 questions**. Answer those 6 and we can build.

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
| **Only the owner logs in.** No worker login, no customer login. | Locked in attendance |
| A generic ledger already exists: `LedgerParty` + `LedgerEntry` | `lib/src/models/ledger.dart` |
| Party types today: `worker`, `supplier` | `lib/src/core/enums.dart` |
| Entry types today: `advance`, `fine`, `deduction`, `payment`, `bill`, `credit` | `lib/src/core/enums.dart` |
| **Balances are never typed in.** They are always added up from entries. | `LedgerParty.balance` doc comment |
| `LedgerEntry` already has `refType` + `refId` to link back to its cause | `lib/src/models/ledger.dart` |
| PDF + share packages are already installed (`pdf`, `printing`, `share_plus`) | `pubspec.yaml` |
| Feature 1 = attendance (being built now). Feature 3 = supplier ledger. | Project plan |

Two things to notice, because they shape everything below:

- **The ledger engine is already generic.** `LedgerRepository.watchParties()`
  already takes a party type as a parameter. If billing means "customers owe
  me money", we extend that engine. We do not build a second one.
- **Nobody except you uses the app.** So an invoice cannot be "approved" by
  anyone. There is no maker-checker. Any workflow we design has exactly one
  human in it.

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
| Size | Reading A **+ 20%**, and it needs a background job or an "generate this month's bills" button |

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
| New data needed | Reading A **plus** a link from attendance to a site/job/customer |
| Ledger impact | Same as Reading A |
| Size | Reading A **+ 30%**, and **it changes the attendance data model** |

**This is the one reading with a hard deadline.** See section 5 — if this is
what you meant, attendance needs a field added *now*, while it is still being
built. Later is expensive.

### Reading F — Purchase bills from suppliers

You receive bills *from* the people you buy from, and track what you owe them.

| | |
| --- | --- |
| Who pays | **You** |
| The document | Their invoice, which you just record (date, amount, bill number) |
| New data needed | Almost nothing — `LedgerEntryType.bill` already exists for exactly this |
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
| E Job work from attendance | Client | Yes | Same as A | Yes | +30%, **changes attendance** |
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

This single question — *how many devices will issue bills?* — is why "number
of devices" is one of the 6 decision forks.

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
  meaning you owe them ₹380 (or they have ₹380 credit with you).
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

Good news: `LedgerEntryType.credit` already exists. The engine is ready. What
is missing is the *document* side — a numbered credit note you can print and
send.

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

This has a direct consequence for the existing code. `LedgerRepository` today
exposes:

```dart
Future<void> deleteEntry(String partyId, String entryId);
```

That is fine for an advance given to a worker by mistake. It is **not** fine
for an invoice entry. Either invoice-backed entries must refuse deletion, or
billing must not use this method. This needs a decision — see section 5.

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
This is a genuine trap. The safe design: **line-level discounts only.**

Assumption: you want simple line discounts, maybe a single invoice-level
discount before tax. Please confirm.

### 2.8 Rounding

Tax creates paise. Customers pay rupees.

- ₹9,000 × 18% = ₹1,620.00. Clean.
- ₹8,475 × 18% = ₹1,525.50. Total ₹10,000.50.

Rounding off the total to the nearest rupee is explicitly permitted (Section
170, CGST Act). So the invoice should show a **"Round off: −₹0.50"** line and a
final total of ₹10,000.

Design rules we recommend:
- Store money as whole **paise integers**, not `double`. Note: the existing
  ledger uses `double` for `amount`. That is a real inconsistency to settle.
- Round **once**, at the invoice total. Never round each line and add up.
- Show the rounding as its own line so the arithmetic is checkable.

### 2.9 Multi-currency

Our guess: **you do not need this.** Rupees only.

Asking anyway, because it is cheap to confirm now and extremely expensive to
add later. If you ever export, or bill a foreign client, say so now and we will
at least store a currency code on each invoice instead of assuming `₹`.

`BusinessSettings` already has a `currencySymbol` field, so the display side is
half-ready. True multi-currency (exchange rates, gain/loss) is a different and
much larger thing.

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
status is one of the 6 forks.

#### If you are registered under the regular scheme

Then the following are required fields on a tax invoice (Rule 46). This is the
honest minimum, not a wishlist:

| Field | Notes |
| --- | --- |
| Your name, address, **GSTIN** | Must be stored in settings. **Not there today.** |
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

- `BusinessSettings` needs your **state code**. It does not have one today.
- `Customer` needs a **state** field, and a GSTIN if registered.
- The invoice stores the split it actually used, forever — never recomputed
  later, because tax rates change.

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
built on.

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
a correct audit trail. Recommended unless cheques are a big part of your
business.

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
`AttendanceEntry` already does with `editedBy` / `editedAt` / `editCount`.
That pattern is already established in this codebase — reuse it.

### 2.18 Smaller edge cases, listed for completeness

- Zero-amount invoice (free sample, warranty replacement) — allow or block?
- Negative line (a returned item on the same bill) — allow or force a credit note?
- Invoice dated in the past (you forgot to bill last week). Attendance already
  has `allowBackdateDays: 7` for exactly this problem. **Should billing reuse
  that limit?** Note the collision: back-dating an invoice while numbers run
  forward produces a bill numbered after a later date — which looks like
  tampering. Safer rule: numbers follow *issue order*, not invoice date.
- Invoice dated in the future — block it.
- Invoice crossing the financial year (dated 31 March, issued 2 April) — which
  year's number series? (Answer: the invoice date's.)
- Same customer name twice ("Sharma Traders" x2). `Worker` already solved this
  with a short `code` field. Reuse the idea.
- Deleting a customer who has invoices. `Worker` is never deleted, only
  archived. **Customers must follow the same rule.**
- Customer phone number changed after the invoice was sent.
- Rate changed since last invoice — does the new rate apply retroactively?
  `Wage` already solved this with append-only, date-effective rates. The same
  pattern works for item prices if you need price history.
- Two invoices to the same customer on the same day — fine, must be allowed.
- Rounding a credit note (same rule as 2.8).
- Very long item descriptions overflowing the PDF.
- 50+ lines on one invoice — pagination and "continued" pages.

---

## 3. Where billing touches attendance and the supplier ledger

This section is the most important technical part of the document, because it
decides whether billing is a new silo or an extension of what exists.

### 3.1 Extending the ledger to customers — the sign convention

The ledger engine should get a third party type. **It should not be rebuilt.**

```dart
enum LedgerPartyType {
  worker('worker'),
  supplier('supplier'),
  customer('customer'),   // proposed addition
}
```

Helpfully, `LedgerEntryType.forParty()` is a `switch` over `LedgerPartyType`
with no default branch. Adding `customer` will therefore **fail to compile**
until someone decides which entry types a customer can have. That is a good
thing — the compiler forces the decision instead of letting it be forgotten.

Now the part that needs care. The arithmetic is in `LedgerEntry`:

```dart
double get signedAmount =>
    direction == LedgerDirection.debit ? amount : -amount;
```

So **debit adds to the balance, credit subtracts.** And the existing defaults are:

| Entry type | Default direction | Effect on balance |
| --- | --- | --- |
| `advance` | debit | +, increases |
| `fine` | debit | + |
| `deduction` | debit | + |
| `payment` | debit | + |
| `bill` | credit | −, decreases |
| `credit` | credit | − |

Read that as one uniform rule and it is consistent: **a positive balance means
the party owes the business.** A supplier `bill` makes the balance negative
(you owe them); paying them (`payment`, debit) brings it back toward zero. A
worker `advance` makes it positive (they owe you).

**But there is a documentation conflict that must be resolved before customers
are added.** The doc comment on `LedgerParty.balance` says:

> A positive `balance` means the worker owes the business (advances taken) **or
> the business owes the supplier** (unpaid bills)

Under the arithmetic above, the second half is backwards: an unpaid supplier
bill produces a *negative* balance, not a positive one. So either the comment
is loose wording for "a non-zero balance means money is outstanding", or the
intended supplier convention is the opposite of the code.

This matters for billing because **a customer invoice must push the balance in
the opposite direction from a supplier bill**, and we cannot pick the right
direction until we know which reading the supplier feature is implementing.
This should be settled with whoever is building feature 3, not guessed at.

Under the "positive = party owes the business" reading (which is what the code
actually does), customer entries work out as:

| What happened | Entry type | Direction | Effect |
| --- | --- | --- | --- |
| You invoice a customer ₹10,620 | invoice | **debit** | +10,620 — they owe you |
| Customer pays ₹5,000 | receipt | **credit** | −5,000 — balance 5,620 |
| You issue a credit note ₹1,180 | credit | credit | −1,180 — balance 4,440 |
| Customer pays ₹5,000 in advance before any bill | receipt | credit | −5,000 — you owe them goods |

Note what this means for the existing enum: **`bill` and `payment` have the
wrong default direction for a customer.** `bill` defaults to credit (payable
side); a sales invoice must be a debit. `payment` defaults to debit; money
received from a customer must be a credit.

Two ways to handle that:

| Option | How | Verdict |
| --- | --- | --- |
| **Add new entry types** — `invoice`, `receipt` | Each type keeps one honest default direction. `forParty(customer)` returns `[invoice, receipt, credit]`. | **Recommended.** Clear, and no existing behaviour changes. |
| **Reuse `bill` / `payment`, override the direction per party** | `LedgerEntry` stores `direction` explicitly, so this works mechanically. | **Not recommended.** `defaultDirection` becomes a lie, and any UI that trusts it shows the wrong sign. |

Also needed on `LedgerParty`: a `linkedCustomerId`, mirroring the existing
`linkedWorkerId`. Or — better — rename the idea to a generic `linkedRefId`.
That is a change to a file another feature owns, so it needs coordination.

### 3.2 Should an invoice post to the ledger automatically?

Recommendation: **yes, and only on issue.**

| Action | Ledger effect |
| --- | --- |
| Create draft | None |
| **Issue** | Write one `invoice` entry, `refType: 'invoice'`, `refId: <invoiceId>` |
| Record payment | Write one `receipt` entry, same `refType`/`refId` if allocated |
| Cancel | Write a reversing entry. **Do not delete the original.** |
| Credit note | Write a `credit` entry linked to the original invoice |
| Delete draft | None — there was nothing posted |

`LedgerEntry` already has `refType` and `refId` for precisely this, described in
the code as "links an entry back to what caused it". So the hook exists. No
model change is needed for the linkage itself.

Two consequences to accept:

1. **Writes must be atomic.** Issuing an invoice writes the invoice document,
   claims the number, and writes the ledger entry. If only part lands, the
   ledger stops matching the invoice list. Firestore transactions handle this,
   but offline transactions have limits — which is yet another reason the
   numbering strategy (2.2) matters.
2. **`deleteEntry` must be blocked for invoice-backed entries.** See 2.6. The
   cleanest rule: `LedgerRepository.deleteEntry` refuses any entry whose
   `refType` is `'invoice'`. That is a change to a shared repository contract
   and needs agreement with the feature-3 owner.

### 3.3 The job-work case — a real integration, with a deadline

If billing means Reading E, then attendance days become invoice lines. That is
a genuine integration, not a coincidence, and it is the one place where
**billing needs something from attendance that attendance does not currently
have.**

Today `AttendanceEntry` holds:

```
workerId, date, cycleKey, status, otHours, note, markedBy, markedAt, ...
```

There is **no site, job, or customer field.** So the app can answer "how many
days did Ramesh work in October?" but cannot answer "how many worker-days did
we supply to Ansal Plaza in October?" — and the second question is the one a
job-work invoice is built from.

What Reading E would require:

| Need | Change | Owner |
| --- | --- | --- |
| Know which client's site a day was worked at | Add `jobId` (or `siteId`) to `AttendanceEntry` | **Attendance — being built now** |
| Pick the site while marking attendance | A selector on the Today screen | Attendance |
| A job/site, belonging to a customer | New `Job` model | Billing |
| A billing rate per job and worker category — different from the worker's own wage | New rate model. **Note: your cost and your bill rate are different numbers.** A helper paid ₹600/day might be billed at ₹900/day. | Billing |
| Build an invoice from a date range + site | Query attendance, group, produce lines | Billing |

Two things worth saying plainly:

- **Your wage rate is not your billing rate.** `Wage` is what you pay. A job
  rate is what you charge. They must be separate fields, or your margin
  disappears into the data model.
- **`AttendanceStatus` already carries the numbers billing would need.** The
  `workedDays` value on each status (present = 1.0, half day = 0.5, double
  shift = 2.0) is exactly the quantity to put on an invoice line. That is a
  nice fit, and not an accident — the enum was designed so calculators never
  hard-code status names. Billing can be a third consumer of the same contract.
  But note a question: should a `holiday` or `paidLeave` day be billable to the
  client? Probably not, and `workedDays` already returns 0.0 for those, so the
  default behaviour is correct.

**The deadline.** Adding `jobId` to `AttendanceEntry` while attendance is still
being written is cheap. Adding it after months of attendance data exists means a
migration, plus a pile of old records with a null job that can never be billed.

So: **if there is any chance billing means job work, say so now.** Even a
nullable `jobId` field reserved today, unused until Phase 2, is worth it. This
is the single most time-sensitive item in this document.

### 3.4 Where billing and the supplier ledger overlap

| Thing | Billing (customers) | Feature 3 (suppliers) | Share it? |
| --- | --- | --- | --- |
| Party + entries engine | yes | yes | **Yes — same engine** |
| Party list screen | yes | yes | Yes, with different labels |
| Statement PDF ("you owe me ₹X") | yes | yes | **Yes — same renderer** |
| Payment entry screen | receipts in | payments out | Yes, with direction flipped |
| Document creation + numbering | **yes, you create it** | no, you only record theirs | **No** |
| GST tax computation | output tax, you charge it | input tax, you claim it | Partly |
| Item master | yes | maybe (what you buy) | Possibly |

The shareable parts are substantial. **The parties, entries, statements and
payment screens should be built once.** If billing is built as its own silo
with its own customer table, you will end up with two balance engines that
disagree — and the whole point of the existing `LedgerParty` design is to
prevent that.

Practical note: three agents are writing code in this repo right now. The
ledger files (`lib/src/core/enums.dart`, `lib/src/models/ledger.dart`,
`lib/src/repositories/repositories.dart`) are shared. Every change proposed in
section 3 touches them. Those edits need sequencing, not three people editing
at once.

---

## 4. The decision forks

Six questions. These are the ones whose answers change the **data model** —
not matters of taste that can be changed later. Ordered by how much the answer
changes the build.

---

### Fork 1 — Who are you billing? *(biggest impact)*

| Option | Consequence for scope |
| --- | --- |
| **1a. Customers** — you sell, they owe you money | Full feature. New `customer` party type, `Customer`, `Invoice`, `InvoiceLine`, numbering, PDF. The largest of the four. |
| **1b. Suppliers** — you record bills you receive | This **is** feature 3. Billing as a separate feature disappears, and we should discuss what feature 2 should be instead. |
| **1c. Workers** — payslips and advance statements | Small. Mostly a PDF of data `PayrollResult` already computes. Could ship in days. |
| **1d. Both customers and suppliers** | 1a, built so suppliers reuse the same engine. Biggest total scope, but no duplicated balance logic. |

---

### Fork 2 — Is a bill a *document* or just a *ledger line*?

| Option | Consequence for scope |
| --- | --- |
| **2a. Ledger line only** — "Sharma Traders, ₹10,620, 7 Oct" with a note, no printable bill | **Smallest possible.** Almost free — the existing ledger engine already does this. No numbering, no GST, no PDF. Could ship in a week. |
| **2b. Full invoice document** — numbered, line items, printable, shareable | The real feature. Brings in numbering (2.2), GST (2.10), PDF (2.16), and draft/issue states (2.1). |
| **2c. Both** — quick ledger entries for cash sales, full invoices when needed | Flexible and realistic, but means two entry paths and two mental models for you to keep straight. |

---

### Fork 3 — What is your GST position?

| Option | Consequence for scope |
| --- | --- |
| **3a. Not registered** | **Tax engine disappears.** No GSTIN, no HSN, no CGST/SGST split, no place of supply. Cuts the invoice work by roughly a third. |
| **3b. Registered, composition scheme** | Almost as small as 3a, plus the mandatory "not eligible to collect tax" line on every bill of supply. |
| **3c. Registered, regular, one state and mostly one tax rate** | Moderate. Tax rate per line, CGST/SGST split, GSTIN fields in settings and on customers. |
| **3d. Registered, regular, multiple rates and inter-state sales** | **Largest tax scope.** HSN/SAC per item, place of supply, automatic IGST vs CGST+SGST, GST summary reports. |

---

### Fork 4 — Where do the amounts on a bill come from?

| Option | Consequence for scope |
| --- | --- |
| **4a. Typed free-hand each time** | Nothing to build beyond the invoice form. Fastest to ship, slowest to use daily. |
| **4b. From a saved item/service list with rates** | Adds an `Item` model and a manage-items screen. Enables sales-by-item reports later. |
| **4c. From attendance days (job work)** | **Requires adding a job/site field to `AttendanceEntry` now, while attendance is being built.** Also needs job-level billing rates, separate from worker wages. The only option with a deadline. |
| **4d. A fixed amount repeating monthly (contracts, AMC, rent)** | Adds a recurring profile and a "generate this month's bills" button. Cannot be truly automatic without a server. |

---

### Fork 5 — How many devices will create bills, and must numbers be gapless?

| Option | Consequence for scope |
| --- | --- |
| **5a. One device only** | Simple local counter. Free. But if you ever add a second device, duplicate numbers appear **silently** — we will not be able to warn you. |
| **5b. Several devices, and numbers must be gapless** | The number is claimed from the server when you issue. **Means you must be online to issue a bill** — bad at a shop counter. |
| **5c. Several devices, and a per-device prefix is acceptable** | Works fully offline, never collides (`A-045`, `B-045`). Whether this satisfies the "consecutive series" rule is a question for your CA. |
| **5d. No numbering needed at all** | Only possible together with 2a (ledger line only) or if you are not GST-registered. Removes the hardest technical problem in this document. |

---

### Fork 6 — Does billing touch stock?

| Option | Consequence for scope |
| --- | --- |
| **6a. No stock at all** | **Recommended for Phase 1.** Nothing extra. Invoices are documents, not inventory movements. |
| **6b. Quantity tracking only** | Needs a stock number per item, decremented on issue — and **purchase entry to increment it**, which pulls in feature 3. Half-tracked stock is worse than none. |
| **6c. Full inventory** — valuation, batches, negative-stock blocking | A product of its own, comparable in size to all three current features combined. Not a Phase 1 item under any answer above. |

---

## 5. A recommended minimal Phase 1

**This is a recommendation, and it is conditional.** It assumes the answers we
would guess: Fork 1a (customers), 2b (real invoice documents), 3c (registered,
single state, mostly one rate), 4a+4b (free text plus a growing item list), 5a
(one device), 6a (no stock). **If any of those guesses is wrong, this plan
changes.** Most importantly: if you answer **4c**, attendance must change this
week, and that reorders everything.

### What Phase 1 would contain

| # | Item | Why it is in Phase 1 |
| --- | --- | --- |
| 1 | `customer` added to `LedgerPartyType`, with `invoice` and `receipt` entry types | Everything else sits on this. Also forces the sign-convention question in 3.1 to be answered. |
| 2 | Customer list: name, phone, address, GSTIN, state. Archive, never delete. | Follows the `Worker` precedent exactly. |
| 3 | Opening balance as a dated **entry**, not a field | Without it, day-one balances are wrong and you stop trusting the app. |
| 4 | Invoice: draft → issue, line items, line discount, one tax rate per line, round-off | The core. Draft/issue is what makes "no silent deletion" enforceable. |
| 5 | Numbering: `FY/0001`, local counter, one device, resets 1 April | Legal requirement, and cheapest correct version. |
| 6 | Issue posts one ledger entry with `refType: 'invoice'` | Keeps balances and invoices from drifting apart. |
| 7 | Payments: cash / UPI / bank / cheque, against the customer's balance (not per-invoice) | Matches how customers actually pay — round amounts, on account. |
| 8 | Cancel an issued invoice (reversing entry, number stays void). **Deletion of an issued invoice is impossible.** | Legal. See 2.6. |
| 9 | A4 PDF with all Rule 46 fields, plus WhatsApp share | The packages are already in `pubspec.yaml`. |
| 10 | Two screens: "who owes me money" and one customer's statement | The two things you will actually open every day. |

### Explicitly **not** in Phase 1

| Left out | Why |
| --- | --- |
| Credit notes as documents | The ledger `credit` type covers the arithmetic. The printable document can wait — unless returns are common in your business, in which case move it in. |
| Per-invoice payment allocation | Ledger-only is enough to answer "what do they owe me". Allocation can be added later without changing stored data, if we use FIFO. |
| Quotations | Cheap **after** invoices exist. Pointless before. |
| Recurring billing | Needs invoices working first. |
| Stock | See Fork 6. |
| Multiple tax rates, HSN codes, inter-state IGST | In only if you answer Fork 3d. |
| Job-work billing from attendance | Phase 2 — **but the `jobId` field on `AttendanceEntry` must be reserved in Phase 1 if there is any chance of it.** |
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
lowered several times. **Confirm the specifics with your CA before we build the
invoice template.** We would rather ask twice than print a non-compliant bill a
thousand times.

### Strongly recommended, but not law

- Draft vs issued as a hard state change (it is what makes the legal rules enforceable)
- Storing money as integer paise rather than floating point
- Rounding once, at the total, and showing the round-off line
- Opening balances as entries rather than a field
- Archiving customers instead of deleting them
- An edit log, following the `editedBy` / `editCount` pattern already in `AttendanceEntry`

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
| 4 | One device issues bills | **Assumed by default.** Please confirm, it is load-bearing. |
| 5 | No stock tracking needed in Phase 1 | Medium |
| 6 | No multi-currency, ever | High |
| 7 | Line-level discounts are enough | Medium |
| 8 | Payments recorded against the customer, not per invoice | Medium — based on how customers usually pay |
| 9 | A4 PDF, not a thermal printer | Medium |
| 10 | The ledger convention is "positive balance = party owes the business" | **From reading the code arithmetic.** The doc comment on `LedgerParty.balance` reads the other way for suppliers. Needs settling with the feature-3 owner. |
| 11 | Billing reuses the existing ledger rather than a new balance engine | High — the engine was clearly designed for this |
| 12 | Job-work billing is not what you meant | **Guess, and the risky one.** If wrong, attendance must change now. |

---

## 8. What we need from you

Answer **Fork 1 through Fork 6** in section 4. Six answers.

If you only have time for two, answer **Fork 1** and **Fork 2** — those two
alone decide whether this feature is a week of work or two months.

And if job work (Fork 4c) is even a possibility, say so first, before anything
else. It is the only answer with a deadline attached.
