# Worker messaging — discussion document

**Status: nothing locked yet.** This is the discovery document — the same
shape as `billing-discussion.md` before the owner answered it. Nothing here
should be built from directly; it exists so the owner can point at the right
options and we end up with a `messaging-requirements.md` that reads like
`billing-requirements.md` does today — a short list of locked decisions.

## Why this document exists

The owner's request, in their own words:

> "should add message a send feature, in which have to send a msg worker by
> admin, present or absent per day and salary slip when the amount is
> settle like, paying salary today so it send msg of break of salary"

Read plainly, this is two asks:

1. Admin tells a worker their attendance status for a day (present / absent).
2. Admin tells a worker their pay break-up when their salary is paid.

That sounds like one small feature. It is not. The reason is a fact about
this app that was decided at the very start and has not changed: **workers
have no login and no app on their phone.** That was a deliberate decision —
owner-only access, no per-worker accounts — and it is still true today
(confirmed by `lib/src/core/roles.dart`, which has exactly two roles, `admin`
and `user`, both meaning *someone who signs in on the business's side*; there
is no third role for a worker).

That one fact rules out the two readings of "send a message" that would be
easiest to build in most apps — a push notification, or an in-app inbox the
worker opens. There is nothing on the worker's end to receive either. So
"send a worker a message" can only mean one of a small number of real
mechanisms, and **they cost wildly different amounts.** Section 1 below is
the single most important thing in this document. Please read it before
anything else.

---

## 1. The mechanism fork — read this first

This app already has exactly one precedent for "get something out of the app
and onto someone's phone": `lib/src/ui/muster/muster_export.dart`. It builds
a PDF or CSV, hands it to the OS share sheet via `share_plus`, and the admin
picks WhatsApp (or email, or anything else installed) to actually send it.
No server. No new account anywhere. That pattern is `share_plus`'s
`Share.shareXFiles(...)`, already wired and already shipping.

Sending a worker a message about their attendance or their pay is the same
kind of problem — text needs to leave the app and land on a specific phone —
and there are exactly four real ways to do it:

| # | Mechanism | Who actually presses "send" | New cost |
|---|---|---|---|
| 1 | **OS share sheet** (what `muster_export.dart` already does) | The **admin**, on their own phone, every single time | None — reuses `share_plus`, already in `pubspec.yaml` |
| 2 | **WhatsApp deep link** (`wa.me/<number>?text=...`) | The **admin**, on their own WhatsApp, every single time | None — just a URL, no package |
| 3 | **Real SMS via a paid gateway** (Twilio, MSG91, etc.) | **Nobody** — the app/backend sends it | A paid SMS provider account, per-message cost, and a Cloud Function or backend service — **none of which exist anywhere in this codebase today** |
| 4 | **WhatsApp Business API** | **Nobody** — fully automated | Meta business verification, pre-approved message templates, a paid API contract, and backend infrastructure. By far the largest of the four. |

The thing to notice: options 1 and 2 are "the app writes the words, the
admin's own thumb sends it." Options 3 and 4 are "the app actually sends it,
no human in the loop" — and that is a genuinely different and much bigger
build, because this app has **no backend of any kind today**. Everything
that exists is Flutter + Firestore, client-side.

Put plainly: "add a message-send feature" sounds like a small addition.
Under options 1–2 it is — a few days of work reusing a pattern that already
ships. Under options 3–4 it is a new kind of project for this app: the first
time it would depend on a paid third party and a server component.

### Fork 1 — Sending mechanism

| Option | What it is | Scope consequence |
|---|---|---|
| **A. OS share sheet** | App builds the message text, hands it to Android/iOS's native share sheet (same as the muster roll export today). Admin picks WhatsApp/SMS/email and taps send. | Cheapest. Ships this week, reusing `muster_export.dart`'s exact pattern. But it is the admin tapping send on their own device every single time — not the app sending anything by itself. |
| **B. WhatsApp deep link** (`wa.me/<number>?text=`) | Narrower than A — specifically opens WhatsApp pre-filled with the worker's number and the message. Admin still taps send themselves, inside their own WhatsApp. | Also free to build (just a URL, no new package). But assumes every worker has WhatsApp, and that the admin is willing to send from their own personal/business WhatsApp number. |
| **C. Real SMS (paid gateway)** | The app (or a small backend function) sends an actual text message. No human taps send. | Needs a paid SMS provider account and per-message cost, plus a backend piece (Cloud Function or similar) that does not exist in this project today. First backend component this app would ever have. |
| **D. WhatsApp Business API** | True automated WhatsApp sending, no human involved, using Meta's business API. | Needs Meta business verification, pre-approved message templates, a paid API relationship, and backend infrastructure. The largest option by a wide margin — likely more build than the rest of this feature combined. |

**This fork decides everything else in this document.** Several of the
scenarios below only make sense for certain answers — they are marked.

---

## 2. What "send the attendance status" actually triggers

### 2.1 One worker, or everyone?

Three real scenarios, not one:

- **One worker, on request.** Admin opens a worker's page, taps "send
  status," the worker gets today's mark. This works under any mechanism.
- **A bulk "send today's status to everyone" button.** This is the one that
  needs careful thought, because of a fact mechanisms A and B both share:
  **each worker needs their own message sent to their own number.** There is
  no "send to 25 people at once" inside a share sheet or a `wa.me` link —
  each is one recipient. So under mechanism A or B, a bulk send is not one
  tap. It is either 25 separate share-sheet taps in a row, or some kind of
  "next worker" queue the app walks the admin through, tap by tap. **This is
  a real UX problem, not a detail to wave past** — an admin with 25 workers
  is not going to tap "share" 25 times, every single day, by hand. Only
  mechanisms C or D (true backend sending) make a genuine one-tap bulk send
  possible.
- **Nobody gets a message unless the admin asks for one, per worker, when
  they want to.** The cheapest real scope: no bulk action at all in v1.

### 2.2 How often, and what's in it

- **Every day, for every worker?** Under mechanism A/B that means the admin
  doing the share-sheet dance daily for every worker — see above. Unlikely
  to actually get used, worth being honest about.
- **Only on request** — the admin decides, worker by worker, when it is
  worth sending. Far more realistic under A/B.
- **Content: just today's mark**, e.g. "Present today" — or **today's mark
  plus a running tally**, e.g. "Present today. 15 Present, 2 Absent so far
  this month." The tally version is not a new calculation — the same
  cycle-counting that already powers the muster roll and `PayrollResult`
  answers it — but it does mean pulling a worker's whole-cycle record, not
  just one day's mark, every time a message is composed.

### 2.3 A rule that must carry over from attendance itself

`AttendanceEntry` treats a missing mark as **"not marked," never "absent."**
A worker whose attendance was simply forgotten for a day must never receive
a message that says "Absent" — that would be the app inventing an answer
nobody actually gave. Any attendance-status message must say "not marked
yet" for a day with no record, exactly as the muster roll already does with
its `--` code.

---

## 3. What "salary slip when the amount is settled" actually triggers

This half of the feature is cheaper than the attendance half, and worth
saying plainly: **the numbers a payslip needs already exist.**
`lib/src/models/payroll_result.dart` computes, per worker per cycle:

- `basePay`, `otPay`, `grossPay` (gross before deductions)
- `lopDays` and the per-day rate used to work out loss-of-pay
- `advances` and `deductions` (pulled from the worker's ledger)
- `netPay` (what actually gets paid)

Every one of these is already shown on the worker-detail screen's "Payable"
card (`_PayableCard` in `lib/src/ui/workers/worker_detail_screen.dart`). So a
salary-slip message is very likely **"take this existing breakdown and
format it as text (and maybe a PDF),"** not "compute something new." That is
a meaningfully smaller build than the attendance-status half.

### 3.1 What "settled" means — and a real gap in what's already built

`PayrollRepository` already has a `lock(result, {by})` method — the existing
"this cycle is paid, now frozen" moment. Attendance for a locked cycle
becomes read-only, and the worker-detail screen already shows a "Locked"
chip when `result.isLocked` is true. This is the obvious trigger: **lock a
cycle → offer to send the slip right there.**

**But there is a gap worth flagging plainly: nothing in the app's UI calls
`.lock()` today.** It was checked directly — the only place `isLocked` is
read is to show the chip; nowhere is there a button that actually locks a
cycle. So "the moment the salary is paid" does not yet exist as a real
action in this app. Building that button is not a messaging task, but
messaging's most natural trigger depends on it existing, so it has to be
built either alongside this feature or just before it, regardless of which
mechanism fork is chosen.

### 3.2 Three ways to trigger the message

- **Tied to `lock()`** — locking a cycle is the one "this is paid" moment,
  and the message is offered on the same screen, same tap.
- **A separate "mark paid and notify" action**, not reusing `lock()` — more
  flexible (can notify for an informal cash payment that isn't a full cycle
  lock yet), but now the app has two different "this is paid" signals that
  can disagree with each other.
- **On-demand, any time, paid or not** — admin can send any worker's current
  breakdown whenever they like. Cheapest to build (reuses the existing card
  verbatim), but the message could go out for a cycle that hasn't actually
  been paid yet, so the wording has to make clear whether this is "what you
  will be paid" or "what you were just paid" — those are different claims.

### 3.3 Format: text, or a document

- **Plain text** — "Ramesh Kumar, Sep 2026: Gross ₹9,000, Advance −₹2,000,
  Fine −₹0, Net ₹7,000." Built entirely from fields that already exist on
  `PayrollResult`. Fits directly into a share-sheet message or a `wa.me`
  text parameter — no new package, no new layout.
- **A PDF/image slip** — a formatted payslip, matching the muster roll's
  existing PDF pattern (`pdf` and `printing` are already in `pubspec.yaml`
  and already used in `MusterExport.buildPdf`). More official-looking, and
  something the worker can keep — but it is genuinely new layout work, not
  free reuse the way the text version is.

---

## 4. Phone numbers — checked, not assumed

`Worker.phone` **already exists** (`lib/src/models/worker.dart:37`), and it
is **optional** — the add/edit worker form labels it "Phone (optional)" and
the validator returns `null` (valid) for an empty field
(`lib/src/ui/workers/worker_form_screen.dart`). So some workers on record
today may genuinely have no number at all, and that is expected, not a bug.

Two things worth flagging precisely, because they are small but concrete:

1. **What happens when the admin tries to message a worker with no phone
   number?** Two honest options: **block** the action with a message
   pointing at "add a phone number first," or **prompt inline** — open a
   small "add a number" field right there in the send dialog, so the admin
   doesn't have to leave the screen, find the worker's edit form, save, and
   come back. Either is small to build; the owner should pick one rather
   than it being decided by whoever writes the code.
2. **The stored number has no country code.** The form strips everything to
   exactly 10 digits (`FilteringTextInputFormatter.digitsOnly`,
   `LengthLimitingTextInputFormatter(10)`) and only *displays* a `+91` prefix
   — it is not part of the stored value. That is completely fine for the
   OS share sheet (option 1), which doesn't need a number at all, the admin
   picks the recipient themselves. It matters for options 2–4, which need a
   full international number (`wa.me/919811012345`, or an SMS gateway's
   destination field) — so `+91` has to be assumed and prepended consistently
   in one place, not re-typed at every call site. Small, but worth getting
   right once rather than finding it wrong later on a bulk send.

---

## 5. Who can send — checked against `roles.dart`

Marking attendance is admin-only today (`Role.canMarkAttendance`). Seeing
computed payroll — gross, deductions, net payable — is also admin-only
(`Role.canViewPayroll`). The owner's own wording ("send msg worker by
admin") matches both of these exactly, and **neither capability currently
has a `Role.user => true` branch**, so this reads as fitting entirely under
the existing admin-only split with no new `Role` getter needed:

- Sending an attendance-status message → gated the same way as
  `canMarkAttendance` (the thing being reported on is already admin-only to
  produce).
- Sending a salary slip → gated the same way as `canViewPayroll` (a normal
  user cannot see this breakdown on screen today, so they should not be able
  to send it to someone else either).

This is a reasonable read, not a certainty — flagging it as such.  One
thing worth asking the owner directly: a normal `user` role **can** already
view attendance (`canViewAttendance` is true for both roles) even though
they cannot mark it. If the owner ever wants a supervisor-type user to be
able to tell a worker "you were marked absent today" without being the one
who marked it, that is a new capability, not something either existing
getter covers. Worth a one-line confirmation, not a blocker.

---

## 6. Language and template — a preference, not a data-model fork

This app's own house voice already leans toward real vernacular words where
they fit — the project is named "Hazri Khata" (*hazri* = attendance, *khata*
= account book) specifically because that is how an owner would say it, not
how a product team would. A message that greets in English only ("Present
today") may read oddly next to that. Worth asking the owner whether the
message text should be Hindi, English, or a mix — but this is a wording
default, changeable later with no effect on the data model, so it does not
need to be answered before building starts. Default assumption unless told
otherwise: plain English text, editable before sending (see below).

Also worth noting for free: under mechanisms 1 and 2, the OS share sheet /
WhatsApp compose box already lets the admin edit the text before actually
tapping send. So "can the admin correct a wrong word before sending" is
already true at no extra cost under those two mechanisms — it stops being
free only under mechanisms 3–4, where there is no human looking at the
message before it goes out, and a bad template becomes a bad message with
nobody catching it.

---

## 7. Decision forks

Ordered biggest-impact first. The owner can answer all of these in one
sitting.

### Fork 1 — Sending mechanism (the big one — see section 1 for full detail)

| Option | What it is | Scope consequence |
|---|---|---|
| A. OS share sheet | Reuses `muster_export.dart`'s exact pattern — app writes the text, admin's phone sends it through whichever app they pick. | Cheapest. Ships this week. Admin taps send every time; the app itself never sends anything. |
| B. WhatsApp deep link | Opens WhatsApp pre-filled to the worker's number. | Also free to build. Assumes every worker has WhatsApp and the admin sends from their own number. |
| C. Real SMS (paid gateway) | App/backend sends a text automatically, no tap needed. | Needs a paid SMS account and a backend function — the first backend piece this app would ever have. Ongoing per-message cost. |
| D. WhatsApp Business API | Fully automated WhatsApp sending. | Needs Meta business verification, approved templates, a paid API relationship, backend infrastructure. The largest option by far. |

### Fork 2 — Bulk sending (only a live question if Fork 1 is A or B)

| Option | What it is | Scope consequence |
|---|---|---|
| A. One worker at a time only | Admin opens each worker, taps send, individually. No bulk button exists. | Cheapest. Honest about what A/B can actually do — no pretending 25 taps is "one button." |
| B. A guided "send to next worker" queue | App walks the admin through every worker needing a message, one share-sheet tap each, with a "next" button between. | Still N taps, but no re-navigating to find each worker. Medium build. |
| C. One digest message to an existing WhatsApp group | App composes one combined message (e.g. everyone's status) and the admin shares it once, to a group that already contains all the workers. | Cheap, but only works if such a group already exists, and it is no longer a message to *that worker's own number* — it's public to the whole group. |
| D. No bulk sending in v1 | Attendance-status messaging ships as one-worker-at-a-time only. | Defer the UX problem entirely; revisit once it's clear the feature gets used daily. |

### Fork 3 — Attendance-status messaging: trigger, frequency and content

| Option | What it is | Scope consequence |
|---|---|---|
| A. On-demand, today's mark only | Admin opens a worker any time, taps send, gets "Present today" (or "not marked yet"). | Cheapest. No tally, no schedule, no new data pulled beyond the one day. |
| B. On-demand, today's mark + month tally | Same trigger, message also includes "15 Present, 2 Absent so far this month." | Still cheap — reuses existing cycle counting — but needs the whole-cycle record pulled every time, not just one day. |
| C. Automatic daily broadcast to every worker | Every employed worker gets a message every day, with no admin tap. | Only realistic under Fork 1 = C or D. Under A/B there is no human willing to tap send 25 times daily — don't pick this unless a backend mechanism was also chosen. |
| D. Skip attendance-status messaging in v1; ship salary slips only | The salary-slip half is cheaper and higher-stakes; attendance-status messaging is the harder half given the bulk-UX problem above. | Legitimate scope-cut — ship the clearly cheaper, clearly wanted half first. |

### Fork 4 — Salary-slip trigger

| Option | What it is | Scope consequence |
|---|---|---|
| A. Tied to `PayrollRepository.lock()` | Locking a cycle (freezing it as paid) is the one "paid" moment; the message is offered on that same screen. | Matches the owner's own words ("paying salary today") most precisely. Note: no screen calls `.lock()` today — that button must be built regardless, as part of this feature or just before it. |
| B. A separate "mark paid and notify" action | A new, lighter "this is paid" flag, independent of `lock()`. | More flexible (covers informal/partial cash payments) but creates two different "paid" signals in the app that can disagree with each other. |
| C. On-demand, any time | Admin sends any worker's current breakdown whenever, paid or not. | Cheapest — reuses the existing payable card verbatim — but the message must clearly say whether this is "what you will be paid" or "what you were paid," since nothing forces it to coincide with an actual payment. |

### Fork 5 — Salary-slip format

| Option | What it is | Scope consequence |
|---|---|---|
| A. Plain text only | "Ramesh Kumar, Sep 2026: Gross ₹9,000, Advance −₹2,000, Net ₹7,000." | Built entirely from existing `PayrollResult` fields. No new package, no layout work. |
| B. PDF/image slip | A formatted payslip document, reusing the muster roll's existing PDF-building pattern. | New layout work (real, but bounded — the `pdf`/`printing` packages are already in the project). More official-looking; a worker can keep it. |
| C. Both | Text as the message body, PDF as an optional attached document. | Sum of A + B's cost — the honest "nicest" option, not the cheapest one. |

### Fork 6 — Missing phone number

| Option | What it is | Scope consequence |
|---|---|---|
| A. Block the action | Admin sees "no phone number on file" and the send button is disabled until one is added via the normal edit-worker screen. | Simplest; no new UI, just a disabled state and a clear reason. |
| B. Prompt inline | A small "add a number" field appears right inside the send dialog, so the admin doesn't have to leave the screen. | One small new UI piece; saves a round trip, especially useful if this comes up often. |

---

## 8. Acceptance criteria that don't depend on an unanswered fork

A few of these hold true no matter which fork answer comes back. Each is a
starting state, an action and an observable outcome.

1. A worker with no phone number on file (`Worker.phone == null` or empty)
   cannot have a message sent to them without the admin first being blocked
   or prompted to add one — the action never silently does nothing, and
   never crashes.
2. A worker whose stored phone number is not exactly 10 digits is treated
   the same as having no number — the send action never attempts to reach
   a malformed number.
3. A worker with no attendance mark recorded for a given day receives a
   message that says "not marked," never "Absent" — a missing record is
   never read as an absence, matching the rule `AttendanceEntry` already
   lives by.
4. A salary-slip message for a worker/cycle shows the exact same gross,
   LOP, advances, deductions and net figures as that worker's "Payable"
   card on the worker-detail screen for the same cycle, at the same moment
   — the message is never computed independently of `PayrollResult`.
5. A signed-in `Role.user` (normal user) attempting to send either kind of
   message is refused with a visible permission message, not a silent
   no-op — matching how every other admin-only action in this app already
   behaves.
6. Composing a message never changes any stored attendance, payroll, or
   ledger record — sending a message about a cycle has zero side effect on
   that cycle's data.

---

## 9. Open questions carried forward, not yet answered

| Question | Why it matters | Current state |
|---|---|---|
| Should a sent message be logged anywhere (a "sent on 13 Oct, to this number" record), so the admin can check later whether they actually sent one? | Not asked by the owner. Cheap to add, easy to forget if decided silently either way. | Not answered. Assume **no log** unless the owner asks for one — under mechanisms 1–2 the app cannot even know for certain the admin actually tapped send inside WhatsApp, only that it handed off the share sheet. |
| Does the business already have a WhatsApp group containing all its workers? | Only relevant to Fork 2 option C. | Not answered — ask only if Fork 2 is being considered. |
| Is the message wording Hindi, English, or mixed? | Preference, not data model — see section 6. | Default: English, editable, unless told otherwise. |

---

## 10. What is already a sufficient building block, and what is genuinely missing

**Sufficient as-is:**
- `Worker.phone` — exists, optional, validated to 10 digits. No model change
  needed for mechanisms 1 or 2.
- `PayrollResult` — already carries every number a salary slip needs
  (`basePay`, `otPay`, `grossPay`, `lopDays`, `advances`, `deductions`,
  `netPay`). A text slip is formatting, not new computation.
- The share pattern in `muster_export.dart` (`share_plus`'s
  `Share.shareXFiles` / the same package also supports plain-text sharing
  without a file) — directly reusable for mechanism 1.

**Genuinely missing, regardless of which fork is chosen:**
- A UI action that actually calls `PayrollRepository.lock()`. This exists
  only as an interface method today; no screen wires it to a button. If
  Fork 4 is answered "A," this has to be built first or alongside.
- Any backend component at all. If Fork 1 is answered "C" or "D," this app
  would be taking on its first server-side piece (a Cloud Function, or
  equivalent) and its first paid third-party dependency. That is worth the
  owner hearing plainly before picking C or D — it is a different kind of
  project, not a bigger version of the same one.
- A consistent place to turn a stored 10-digit number into a full
  international number (prepending `+91`). Needed only for Fork 1 = B, C,
  or D — not needed at all for Fork 1 = A.
