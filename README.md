# Hazri Khata

*Hazri* (attendance) + *khata* (account book) — the two things this app does, named
the way an owner would say them, not the way a product team would.

Attendance, billing and supplier ledger for small businesses. Flutter + Firestore,
offline-first, owner-operated.

Three features, built in order:

1. **Attendance** — daily marking, muster roll, payroll. *In progress.*
2. **Billing** — requirements being settled.
3. **Supplier ledger** — reuses the ledger engine built for feature 1.

## Design

### One attendance record, two payroll calculators

A worker carries a `wageType` of `monthly` or `daily`. The attendance document is
identical either way, and the calculator branches at the end of the cycle.

The two run in opposite directions. **Monthly is a deduction model**: start from
full salary, subtract loss of pay. **Daily is an accumulation model**: start from
zero, add up what was earned. The same `ABSENT` mark therefore means "deduct one
day" for one worker and "add nothing" for another, and the marking screen never
needs to know which.

`AttendanceStatus` carries the three numbers that make this work —
`workedDays`, `lopUnitsMonthly`, `payableUnitsDaily` — so the pay arithmetic
reads values off the enum instead of hard-coding status names.

### Rates are append-only

A raise writes a new `Wage` row and closes the previous one's `effectiveTo`. It
never overwrites the old amount. Pay is always computed from the rate **effective
on each specific date**, which is what stops a change made today from silently
rewriting last month's payroll. A mid-cycle raise is paid as two pro-rated
segments.

### A missing record means "not marked"

Attendance uses a composite document id, `{workerId}_{yyyyMMdd}`. Two things fall
out of that: marking one worker twice on one day is structurally impossible, and
an absent *document* naturally reads as unknown. Nothing in the app may treat a
missing record as `ABSENT` — a forgotten mark must never become a deduction.

### One ledger engine, two party types

Worker advances and supplier accounts are the same problem: a party, dated
entries, and a balance derived by summing them. So there is a single `ledgers`
collection discriminated by `partyType` (`worker` | `supplier`). Balances are
always recomputed from entries inside a transaction, never written directly.
Feature 3 adds supplier parties rather than a second implementation.

## Layout

```
lib/src/core/           enums, cycle resolver   (the contract)
lib/src/models/         domain models, no Firestore imports
lib/src/repositories/   abstract interfaces     (the seam)
lib/src/payroll/        the two calculators
lib/src/data/firebase/  Firestore implementations
lib/src/data/fakes/     in-memory fakes, so the UI runs without Firebase
lib/src/ui/             screens
```

Models deliberately do not import `cloud_firestore`. `Timestamp` is converted at
the data layer's boundary, which keeps the domain testable and lets the UI run on
fakes.

## Running it

```bash
flutter pub get
flutter test
flutter run
```

Firebase needs your own project before the Firestore layer will connect — see
`docs/firebase-setup.md`. The app runs against in-memory fakes without it.

## Payroll policy

Defaults, all configurable in Settings:

| Setting | Default |
|---|---|
| Weekly off | Sunday |
| Payroll cycle | Calendar month (`cycleStartDay: 1`; set 26 for 26th–25th) |
| Salary divisor | Calendar days in month |
| Overtime multiplier | 1.5× |
| Backdate window | 7 days |
| Sandwich rule | Off |
| Daily-wage weekly off paid | Off |

A fully-present monthly worker resolves to **exactly** their salary under the
calendar divisor. That invariant is asserted in the tests for 28, 30 and 31-day
months.

> **Note:** the `fixed26` and `workingDays` divisors currently count eligibility
> in calendar days, which overpays at full attendance. Only `calendar` is
> considered correct today. See the open issue before enabling the others.
