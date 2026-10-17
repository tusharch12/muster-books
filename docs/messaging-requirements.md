# Worker &amp; bill messaging — requirements (LOCKED)

**Status (2026-10-17): locked.** This used to be the discovery document for
worker messaging only, with "nothing locked yet" at the top. The owner has
now answered every data-model fork below, and the ask has grown to cover
bills as well. This version reads like `billing-requirements.md` does today
— a short list of decisions a tech lead can build from, plus one new section
(§7) covering a piece of scope — sharing a bill — that the original document
never touched at all.

Nothing below should be read as "still open" unless it is explicitly marked
as a default we chose on the owner's behalf rather than something they were
asked.

---

## Why this document exists

The owner's first request, in their own words:

> "should add message a send feature, in which have to send a msg worker by
> admin, present or absent per day and salary slip when the amount is
> settle like, paying salary today so it send msg of break of salary"

That request sat undecided while this document laid out the mechanism
options. The owner then came back with a more concrete ask, which is what
this version is built against:

> "client to add whatsapp messaging system, like user can be send msg on
> whatsapp to their workers still date attendence and full attendence of
> month, and also share their payout with calculations, also bills."

Read plainly, that is four things, not two:

1. Send a worker their attendance status for a specific day.
2. Send a worker their **full month's** attendance — not a tally number,
   the whole month, date by date.
3. Send a worker their payout/salary breakdown **with the calculation
   shown** — not just the final rupee figure.
4. Send a **bill** over WhatsApp — a sales bill to a customer, or a record
   of a purchase bill to a supplier. New scope. Not mentioned anywhere in
   the first draft of this document.

One fact about this app has not changed and still drives everything below:
**workers have no login and no app on their phone** (`lib/src/core/roles.dart`
still has exactly two roles, both meaning "someone who signs in on the
business's side"). So every message below still has to leave the app
through the admin's own thumb, onto the recipient's ordinary phone — nothing
here is a push notification or an in-app inbox.

The owner was then asked the one fork that actually changes the UX shape:
share-sheet (can attach a PDF, but opens an app picker) versus a direct
WhatsApp deep link (plain text only, jumps straight into WhatsApp).

> **The owner chose plain text, direct WhatsApp deep link, for everything.**
> No PDFs, no share sheet, no backend, no paid SMS/WhatsApp Business API.

That one sentence is Fork 1, closed. It decides the shape of all three
message types and the new bills section — see §8 for the full fork table,
now written as decisions rather than open questions.

---

## 1. The mechanism — locked to a WhatsApp deep link, plain text

This is now built, not debated, so the comparison with the other three
mechanisms (OS share sheet, paid SMS gateway, WhatsApp Business API) that
filled the first draft's §1 has been removed. What is being built:

```
https://wa.me/<countrycode><10-digit number>?text=<url-encoded message>
```

Opened with `url_launcher`'s `launchUrl`. The admin's thumb still taps
"send" inside their own WhatsApp — the app only pre-fills the chat box. No
server, no new account, no paid API, no attached file of any kind (no PDF,
no image) for any of the three message types or for bills.

**New and genuinely missing:** `url_launcher` is **not** in `pubspec.yaml`
today. Confirmed by reading it directly — the export/share dependencies
present are `pdf`, `printing`, `csv`, `share_plus`, `path_provider`; no
`url_launcher`. It must be added before any of this can be built. It is a
small, free, well-maintained Flutter-team package with no backend
implications — the "trivial, no new cost" category, not the "new kind of
project" category the paid-gateway options would have been.

If WhatsApp is not installed on the admin's phone, `launchUrl` either falls
back to WhatsApp Web in a browser or fails outright, depending on platform —
this is a `url_launcher` behaviour, not something this app controls. The
only requirement on this app's side: if the launch fails, show a plain
error ("Could not open WhatsApp") rather than doing nothing silently. This
is a UX default, not a fork — it does not change the data model.

---

## 2. Attendance messaging — today's status, and the full month

Two separate actions, not one combined message. The owner's two asks
("still date attendence" and "full attendence of month") are different
shapes of the same underlying data and are kept as two buttons, so a short
check-in and a full-month record don't fight each other inside one message.

### 2.1 Action one — "Send today's status"

On-demand, one worker at a time (ties to Fork 3 Option A from the original
draft, now locked). Admin opens a worker, taps send, the worker gets:

- **"Ramesh Kumar — 17 Oct 2026: Present today."** if marked.
- **"Ramesh Kumar — 17 Oct 2026: Half day."** / **"Weekly off today."** /
  **"Holiday today."** etc. — the full status label
  (`AttendanceStatus.label`), not the muster roll's short code. A code like
  `HD` means nothing to a worker reading a text message; a code only
  belongs on a printed register an admin is trained to read.
- **"Ramesh Kumar — 17 Oct 2026: Not marked yet."** when there is no
  `AttendanceEntry` for that day. **Never** "Absent" for a missing record —
  this is not a new rule, it is the same rule `AttendanceEntry` already
  lives by, and the muster roll already renders a missing mark as `--` for
  exactly this reason (`lib/src/ui/muster/muster_export.dart`).

No new computation. This reads one day's `AttendanceEntry` (or its
absence), the same read the Today screen and muster roll already do.

### 2.2 Action two — "Send this month's attendance"

This is the piece the original document's Fork 3 only partly covered —
that fork only considered a running tally ("15 Present, 2 Absent so far").
The owner's new wording ("full attendence of month") asks for the complete
month, date by date, not a count.

**Still one WhatsApp text message** — there is no length problem in
practice for roughly 30 lines of short status text, but "technically fits"
is not the same as "readable," so the shape is specified precisely:

- Pulled from the **current payroll cycle** — the same cycle already shown
  on the worker-detail screen's Payable card and the same data the muster
  roll and `markableWorkersProvider`/`cycleEntriesProvider` already compute.
  No new attendance query, no new calculation — only new text formatting
  over data that already exists.
- **Grouped by run, not listed day by day with commas.** Consecutive days
  sharing the same status collapse into one line with a date range and a
  day count; a single day on its own, or a day that breaks a run, gets its
  own line. Example, for a worker who joined mid-cycle with a mix of
  statuses:

  ```
  Hazri Khata — Sharma Hardware
  Ramesh Kumar — Attendance, Oct 2026 (1–17 Oct)

  1–8 Oct: Present (8 days)
  9 Oct: Weekly off
  10–14 Oct: Present (5 days)
  15 Oct: Absent
  16 Oct: Not marked yet
  17 Oct: Present

  Total: 14 Present, 1 Absent, 1 Weekly off, 1 not marked.
  ```

  This is the same run-length idea the muster roll's own per-day code row
  already encodes, just rendered as full words and a date range instead of
  a row of single-letter codes — "readable on a phone screen," not "a wall
  of commas."
- **A missing day is "Not marked yet," never "Absent,"** the same rule as
  §2.1, applied line by line across the month, not just on the one day a
  tally might have hidden it.
- The message covers the cycle from its start date up to **today, or the
  cycle's end date, whichever is earlier** — so mid-cycle this is "so far
  this month," and after the cycle closes it is the whole month. This is a
  reasonable default, not something the owner was explicitly asked; flagging
  it as such because "which dates, exactly" is cheap to get wrong silently.
- **Which cycle:** the action sends whichever cycle is currently on screen
  (the same one the Payable card already shows) — there is no cycle picker
  in v1. Default, not explicitly asked.

---

## 3. Salary-slip messaging — on demand, plain text, with the calculation shown

**Locked trigger: on-demand, any time** (Fork 4 Option C). This
deliberately avoids the prerequisite the first draft flagged in its old
§3.1: `PayrollRepository.lock()` exists as an interface method today, but
**no screen calls it**. Building a "lock this cycle" button stays out of
scope for this feature. If that button is ever built, tying the slip to
`.lock()` (the old Fork 4 Option A) is a natural follow-up enhancement, not
part of this lock.

**Locked format: plain text** (Fork 5 Option A), forced by Fork 1 anyway —
there is no PDF attachment path once the mechanism is a `wa.me` text link.

**"With calculations" (the owner's own phrase) means the breakdown, not
just the final number.** The message must carry the same fields, in the
same order, as the worker-detail screen's existing `_PayableCard`
(`lib/src/ui/workers/worker_detail_screen.dart`) — this is not a new
decision, it restates acceptance criterion 4 from the original draft's §8,
which stays in force:

```
Hazri Khata — Sharma Hardware
Ramesh Kumar — Payslip, Oct 2026 (as of 17 Oct 2026)

Per day: ₹300.00
Loss of pay (2 days): -₹600
Base pay: ₹8,400
Overtime (6h): +₹450
Gross: ₹8,850
Advances taken: -₹2,000
Fines/deductions: -₹200
Net payout: ₹6,650

[closing line — see below]
```

Every figure above is read off `PayrollResult` verbatim — `perDay`,
`lopDays`, `basePay`, `otPay`, `grossPay`, `advances`, `deductions`,
`netPay` — exactly the fields `_PayableCard` already renders. No new
computation anywhere in this feature.

**The closing line must say whether this is a promise or a receipt**,
because Fork 4 = C means the message can go out for a cycle that has not
actually been paid:

- If `PayrollRepository.isLocked(workerId, cycleKey)` is true: *"This has
  been paid for this cycle."*
- If not locked: *"This is the current calculation for this cycle — it may
  still change before the cycle closes."*

This is the same honesty problem the first draft flagged under Fork 4
Option C and is carried forward unchanged, now as a locked requirement
rather than an open question.

---

## 4. Phone numbers — three sources now, not one

The original draft only had to deal with `Worker.phone`. Bills add two
more, and all three need the same treatment:

| Source | Where | Notes |
| --- | --- | --- |
| `Worker.phone` | `lib/src/models/worker.dart` | Optional. Form strips to exactly 10 digits (`digitsOnly` + `LengthLimitingTextInputFormatter(10)`); empty is valid. |
| `LedgerParty.phone` | `lib/src/models/ledger.dart` | Optional, unvalidated at the model layer, same house rule as `Worker.phone`. Used for a bill against a real customer or supplier account. |
| `Bill.customerPhone` | `lib/src/models/bill.dart` | Set only when `Bill.isWalkIn` (`partyId == null`) — a walk-in sale has no `LedgerParty` to read a phone from at all, so the bill carries its own. Unvalidated, same house rule. |

**Locked: block the action, don't prompt inline** (Fork 6 Option A). A
missing or malformed number disables the send action with a visible reason
("No phone number on file" / "Phone number looks incomplete"). No inline
"add a number here" field in v1 — the admin goes to the normal edit
screen (worker edit, or the party's edit form) and comes back. This is the
original Fork 6 answer, now explicitly extended to all three sources above,
including the walk-in case which the first draft never had to consider.

**Malformed is treated identically to missing**, for all three sources —
not exactly 10 digits after stripping non-digit characters blocks the
action exactly as an empty field does. This was already an acceptance
criterion in the original draft's §8 and is unchanged.

**New, genuinely missing: a single shared phone-formatting function.**
Every one of the three sources stores a bare 10-digit number with no
country code, and every `wa.me` link needs the full international form
(`919811012345`, no `+`, no spaces). This must be **one function**, not
three copies in three screens:

```dart
// Recommended location: lib/src/core/phone.dart
// (core/ already holds the domain contracts with no Firestore/UI
// dependency — the cycle resolver and the enums live there for the same
// reason: this is a pure function every screen calls, not a widget.)
String? toWhatsAppNumber(String? raw, {String countryCode = '91'});
```

Returns `null` for anything that isn't exactly 10 digits after stripping
non-digit characters, so "is this number usable" and "what does the link
look like" are answered in exactly one place, not re-typed at every call
site — the same risk the first draft already flagged under its old §10,
now actually load-bearing because there are three call sites instead of
one.

---

## 5. Who can send — worker messaging only (bills have their own call, §7)

Unchanged from the original draft, and still a reasonable reading rather
than a certainty:

- Sending an attendance-status message (today or the full month) is gated
  the same way as `canMarkAttendance` — admin-only, because the thing being
  reported on is already admin-only to produce.
- Sending a salary slip is gated the same way as `canViewPayroll` —
  admin-only, because a normal `Role.user` cannot see this breakdown on
  screen today and should not be able to send it to someone else either.

Neither `Role` getter currently has a `Role.user => true` branch for these,
so nothing new needs to be built into `roles.dart` for worker messaging.
One thing still worth a one-line confirmation from the owner, carried over
unchanged from the first draft: a normal `user` **can** already view
attendance (`canViewAttendance` is true for both roles) even though they
cannot mark it — if the owner ever wants a supervisor-type user to relay
"you were marked absent today" without being the one who marked it, that is
a new capability, not something either existing getter covers.

---

## 6. Language and template — a preference, not a data-model fork

Still a wording default, not a decision this document needs to force before
building starts. Default assumption unless told otherwise: **plain English
text, editable before sending.** Because every message is a `wa.me` deep
link, the admin always lands inside WhatsApp's own compose box with the
text pre-filled and can correct a wrong word before actually tapping send —
this is true for every message type in this document, including bills, at
no extra cost.

---

## 7. New scope: sharing a bill over WhatsApp

This did not exist anywhere in the original document — it was scoped
entirely around worker messaging. The owner's "also bills" is new ground,
checked against the current `Bill` model and `bill_detail_screen.dart`
directly rather than guessed at.

### 7.1 Where the phone number comes from

A bill can exist two ways today (`lib/src/models/bill.dart`):

- **Party-backed** (`Bill.partyId` set) — the phone is `LedgerParty.phone`,
  looked up via `ledgerPartyProvider`, exactly the pattern
  `lib/src/ui/home/home_screen.dart`'s `_RecentBillRow` already uses to
  resolve a bill's party.
- **Walk-in** (`Bill.isWalkIn`, `partyId == null`) — there is no
  `LedgerParty` at all; the phone (if any) is `Bill.customerPhone`, typed
  directly on the bill.

Both go through the same `toWhatsAppNumber` helper from §4, and both block
identically on missing or malformed numbers, per Fork 6.

### 7.2 Where the action lives, and who may use it

**Checked, not assumed:** `BillDetailScreen` (`lib/src/ui/ledger/
bill_detail_screen.dart`) is reachable today from four places —
`activity_screen.dart`, `bills_tab.dart`, `home_screen.dart`'s recent-bills
strip, and `ledger_screen.dart` — and **none of those four pushes, and
nothing inside `BillDetailScreen` itself, gates entry by role.** The only
role check anywhere on that screen today is on the void action
(`role.canVoidLedgerEntries`, admin-only). Any signed-in user, admin or
`Role.user`, can already open any bill and see every figure on it.

This raises the one new permissions question this feature introduces —
the original document's §5 never had to ask it, because that section was
only about worker messaging. Two readings:

- **Gate sharing the same as creating** (`Role.canCreateBills`) — but this
  happens to be `true` for both roles already (the owner's confirmed
  decision in `docs/billing-discussion.md`: a normal user posts bills
  directly), so this option changes nothing in practice today.
- **Gate sharing the same as viewing** — i.e., no new check at all: if a
  role can already open `BillDetailScreen` and read every figure on it,
  it can share the same figures onward. Sharing is reading, not writing.

**Our call: the second reading — no new permission check.** Reasoning: the
bill's numbers are already fully visible to anyone who can reach this
screen; a WhatsApp share button adds no information a `Role.user` could not
already read and relay by hand. Tying it to `canCreateBills` would be
tying a read action to a write capability for no reason the owner has
given, and would need revisiting the moment a future role exists that can
view bills but not create them — a case this app does not have today but
the capability-getter pattern in `roles.dart` is explicitly designed to
make cheap to add later. **This is our own call, not something the owner
was asked — flagging it plainly, because it is the one place in this whole
document where we are choosing on the owner's behalf rather than reporting
their answer.**

### 7.3 Message shape

Mirrors `bill_detail_screen.dart`'s own rendering order exactly — nothing
here is computed independently of what the screen already shows:

```
Hazri Khata — Sharma Hardware
Sales bill #337 — Sharma Traders
17 Oct 2026

1. Cement 20 bags x ₹450.00 = ₹9,000
2. Transport x ₹1 = ₹200
   Discount: -5% (-₹460)

Item subtotal: ₹9,540
Bill discount (-₹500): -₹500
GST (18%): +₹1,627.20
Total: ₹10,667.20

Thank you for your business!
```

Decisions inside that shape:

- **The direction label reuses `LedgerVocabulary.billLabel`** — "Sales
  bill" for a customer, "Bill received" for a supplier's bill being
  recorded — so a sales bill and a purchase bill read correctly rather than
  both saying the generic "Bill." For a walk-in bill, which is always a
  sale, the label is the customer-direction one.
- **Line items are included, not just the subtotal/discount/GST/total
  breakdown.** This is a call, not an owner answer — the task description
  left it open deliberately. Reasoning: a bill is the one message type in
  this document that the recipient may genuinely need to check against
  what they bought, the way a paper bill is checked at a counter; a
  totals-only message is fine for an internal reminder but is a worse bill.
  If this turns out too long for some bills (a 20-line purchase order),
  that is a real future problem, but not one to solve by guessing now.
- **The name shown** is `bill.customerName` for a walk-in bill, the
  party's name otherwise — exactly what `_BillBody.billedTo` already
  computes on screen, reused rather than recomputed.
- **The figures shown are `bill.itemSubtotal`, `bill.discount`,
  `bill.taxAmount`/`gstPercent`, and `bill.total`** — the exact getters
  `bill_detail_screen.dart` renders, in the same order, never a
  separately-computed total.

### 7.4 Can a voided bill be shared?

**Our recommendation: no.** The send action is hidden (or disabled with a
reason, matching the void state banner already on screen) once
`bill.isVoided` is true. This is **our own call**, not an owner answer —
flagging it as such. Reasoning: a voided bill is, by the app's own
definition, a transaction the business is telling everyone to disregard
(`VoidedBadge`, the void-reason banner already on `BillDetailScreen`).
Sending its figures onward to a customer or supplier after voiding it
risks exactly the confusion voiding was meant to resolve — "which total do
I actually owe you, the one on this message or the one you told me was
cancelled." If the owner wants the ability to re-send a voided bill
(perhaps to show a supplier it was cancelled, with the void reason
included), that is a different message entirely, not this one, and worth a
one-line confirmation rather than silently building it.

---

## 8. Decision forks — all locked

The six forks from the first draft, each now closed. Tagged per the
owner's own words where we have them, and marked as our own default where
we are choosing on their behalf.

### Fork 1 — Sending mechanism → **B. WhatsApp deep link.** *(Owner-answered.)*

> "The owner chose plain text, direct WhatsApp deep link, for everything.
> No PDFs, no share sheet, no backend, no paid SMS/WhatsApp Business API."

Applies uniformly to all three message types and to bills. Needs
`url_launcher` added to `pubspec.yaml` — see §1. Free, no backend, no paid
third party.

### Fork 2 — Bulk sending → **D. No bulk sending in v1.** *(Our default.)*

Not explicitly asked. Chosen because it is consistent with the "cheapest,
most honest" framing the first draft already gave mechanism B — under a
`wa.me` link there is no "send to 25 people at once," only 25 individual
taps, and pretending otherwise with a "next worker" queue is a real UX
build for a daily habit nobody has confirmed wanting yet. One
worker/bill/slip at a time, admin taps send each time.

### Fork 3 — Attendance-status content → **A and B, as two separate actions.** *(Owner-answered, extended by us.)*

The owner's new wording ("still date attendence and full attendence of
month") asks for both a single day and the full month — not a tally, which
is what the original Fork 3 Option B offered. "Send today's status" and
"Send this month's attendance" are kept as two buttons rather than merged
into one message. See §2 for the exact text shape of each, including the
run-length grouping decision for the month view, which is **our own call**
on how to keep a full month's data readable in one text message rather
than a wall of commas.

### Fork 4 — Salary-slip trigger → **C. On-demand, any time.** *(Owner-answered.)*

Deliberately avoids building a UI for `PayrollRepository.lock()`, which has
no screen calling it today — that stays out of scope here. Fork 4 Option A
(tied to `.lock()`) remains a natural future enhancement once a "lock this
cycle" button exists, not something being built now. The message must say
plainly whether the cycle is paid or still provisional — see §3.

### Fork 5 — Salary-slip format → **A. Plain text.** *(Forced by Fork 1.)*

"With calculations" (the owner's own phrase) means the actual breakdown —
gross, OT, LOP, advances/deductions, net — shown as separate lines, not
collapsed into the final number. Matches `_PayableCard`'s fields exactly.
No PDF attachment, because Fork 1 rules that path out entirely.

### Fork 6 — Missing/malformed phone → **A. Block the action.** *(Owner-answered, extended by us.)*

Disabled send action with a clear reason, no inline add-number prompt in
v1. Now covers **three** phone sources, not just `Worker.phone` — see §4:
also `LedgerParty.phone` and `Bill.customerPhone` for a walk-in. Same
"malformed counts as missing" rule applied to all three.

---

## 9. Acceptance criteria — the full list to build against

Every criterion below is a starting state, an action, and an observable
outcome. This supersedes the original draft's §8 — it is the one list QA
and the dev building this should work from, covering daily attendance,
full-month attendance, the salary slip, and bill sharing together.

**Mechanism and phone numbers (all message types)**

1. Given a worker, party, or walk-in bill with no phone number on file (null
   or empty after `toWhatsAppNumber` is applied), the relevant send action
   is disabled with a visible reason ("No phone number on file") — the
   action never silently does nothing, and never crashes.
2. Given a stored phone number that is not exactly 10 digits after
   stripping non-digit characters, the send action is disabled with the
   same reason as a missing number — a malformed number is never passed to
   a `wa.me` link.
3. Given a worker with phone `9811012345`, when any send action is
   triggered, the generated link is exactly
   `https://wa.me/919811012345?text=<url-encoded message>`, opened via
   `url_launcher`'s `launchUrl` — never `share_plus`, never a file
   attachment of any kind.
4. Composing any message of any type never writes to Firestore — no
   attendance, payroll, ledger, or bill record changes as a side effect of
   sending a message.
5. A signed-in `Role.user` attempting to send an attendance-status message
   or a salary slip is refused with a visible permission message, not a
   silent no-op.

**Daily attendance status**

6. A worker marked `present` today receives "Present today" (or the
   equivalent phrasing with the worker's name and today's date) when the
   admin taps "Send today's status."
7. A worker marked `halfDay`, `weeklyOff`, or `holiday` today receives the
   full status label (e.g. "Half day," "Weekly off today"), never the
   muster roll's short code (`HD`, `WO`).
8. A worker with no `AttendanceEntry` for today receives a message that
   says "Not marked yet" — never "Absent."

**Full-month attendance**

9. A worker present every day of a 17-day-old cycle with no gaps receives
   one line: a single date range (e.g. "1–17 Oct: Present (17 days)"), not
   17 separate lines.
10. A worker with a mix of statuses across a cycle (e.g. 8 days present, 1
    weekly off, 5 days present, 1 absent, 1 not marked, 1 present) receives
    one line per run of identical consecutive status, in date order, each
    showing its date range (or single date) and, for a multi-day run, a day
    count.
11. Any day with no `AttendanceEntry` inside the reported range appears as
    "Not marked yet" in its own line or run — never folded into, or
    mislabelled as, "Absent."
12. The message's per-status day counts (e.g. "14 Present, 1 Absent") sum
    to exactly the number of days in the reported range, and match what the
    muster roll would show for the same worker and cycle.
13. The reported range ends at today for a cycle still in progress, and at
    the cycle's own end date once the cycle has closed — never a date past
    either boundary.

**Salary slip**

14. A salary-slip message for a worker/cycle shows `perDay`, `lopDays` (if
    monthly and > 0), `basePay`, `otPay`, `grossPay`, `advances`,
    `deductions`, and `netPay` as separate lines, each matching exactly the
    same figures `_PayableCard` shows for that worker and cycle at the same
    moment — never a figure computed independently of `PayrollResult`.
15. Given a cycle where `PayrollRepository.isLocked` is true, the message's
    closing line states the cycle has been paid.
16. Given a cycle where `isLocked` is false, the message's closing line
    states this is the current calculation and may still change — never
    phrased as a completed payment.

**Bill sharing**

17. Given a party-backed bill whose `LedgerParty.phone` is missing or
    malformed, the "Send via WhatsApp" action on `BillDetailScreen` is
    disabled with the same reason text as criterion 1/2.
18. Given a walk-in bill (`Bill.isWalkIn`) whose `customerPhone` is missing
    or malformed, the "Send via WhatsApp" action is disabled identically to
    criterion 17 — a walk-in bill with no phone blocks exactly the same way
    a party-backed bill with no phone does.
19. Given a voided bill (`bill.isVoided == true`), the "Send via WhatsApp"
    action is not shown (or is disabled), regardless of whether a phone
    number is on file.
20. Given an un-voided, party-backed sales bill with a valid phone, the
    generated message's item subtotal, bill discount, GST amount, and total
    exactly equal `bill.itemSubtotal`, `bill.discount?.amountOff(...)`,
    `bill.taxAmount`, and `bill.total` as currently rendered on
    `BillDetailScreen` for that same bill — never a figure computed a
    second time independently.
21. Given a sales bill (customer party or walk-in), the message's direction
    label reads `LedgerVocabulary.billLabel` for the customer direction
    ("Sales bill"); given a purchase bill (supplier party), it reads the
    supplier direction's label ("Bill received") — never the generic
    "Bill" for either.
22. Any signed-in user who can already open `BillDetailScreen` for a given
    bill (today: both `Role.admin` and `Role.user`, since nothing gates
    entry to that screen) can also see and use the "Send via WhatsApp"
    action on it — sharing is never gated more tightly than viewing.

---

## 10. Open questions carried forward, not yet answered

Trimmed to what is genuinely still open after this lock — everything the
first draft listed here that Fork 1–6 has since answered is removed.

| Question | Why it matters | Current state |
| --- | --- | --- |
| Should a sent message be logged anywhere ("sent on 17 Oct, to this number")? | Cheap to add, easy to forget if decided silently either way. | Not answered. Assume **no log** unless the owner asks — under a `wa.me` deep link the app cannot even know for certain the admin actually tapped send inside WhatsApp, only that it handed off the pre-filled chat. |
| A supervisor-type `user` relaying attendance without being the one who marked it. | Carried over from §5 — a real gap in the current admin-only gating if the owner ever wants it. | Not answered — ask only if it comes up. |
| Can a voided bill ever be re-sent, carrying its void reason, for a supplier/customer who needs to see the cancellation itself? | Raised in §7.4 — different message from the one built here. | Not answered. Default: no send action at all for a voided bill. |
| Is the message wording Hindi, English, or mixed? | Preference, not data model — see §6. | Default: English, editable, unless told otherwise. |

---

## 11. What's genuinely new or missing as of this lock

**New dependency, trivial:**
- `url_launcher` — not in `pubspec.yaml` today (confirmed by reading it
  directly). Free, no backend, no paid relationship. Needed for every
  `wa.me` deep link in this document.

**New shared code, not yet written:**
- A single phone-to-international-format function — recommended at
  `lib/src/core/phone.dart`, signature `String? toWhatsAppNumber(String?
  raw, {String countryCode = '91'})` — used by all three message types and
  by bill sharing, so the "10 digits, no country code, treat malformed as
  missing" rule lives in one place instead of three. See §4.

**A decision made on the owner's behalf, worth a second look:**
- §7.2 — sharing a bill is gated the same as *viewing* one (today: no role
  check at all, since nothing gates entry to `BillDetailScreen`), not the
  same as *creating* one (`Role.canCreateBills`). The two happen to produce
  the same answer today because `canCreateBills` is already `true` for
  both roles, but the reasoning differs and would diverge the moment a
  view-only role exists. Flagged plainly in §7.2 as our call, not the
  owner's.

**Everything else needed already exists:** `Worker.phone`, `LedgerParty.phone`,
`Bill.customerPhone`, `PayrollResult`'s full breakdown, `AttendanceEntry`'s
"missing means not marked" rule, `LedgerVocabulary.billLabel`, and
`Bill.itemSubtotal`/`discount`/`taxAmount`/`total` are all already built and
need no model change for anything in this document — the work here is
reading them and formatting text, not new computation anywhere.
