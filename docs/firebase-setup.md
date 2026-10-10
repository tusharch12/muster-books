# Firebase setup

You need your own Firebase project. Until step 2 is done,
`lib/firebase_options.dart` is a template and the app throws
`UnsupportedError` on startup, by design.

Run everything from the project root.

## 1. Create the project

<https://console.firebase.google.com> → **Add project**.

- Google Analytics: not needed, skip it.
- Then **Build → Firestore Database → Create database**.
  - Mode: **production** (the rules in this repo replace the defaults in step 4).
  - Location: pick the region closest to your users; it cannot be changed later.

## 2. Generate `lib/firebase_options.dart`

```bash
dart pub global activate flutterfire_cli
npm install -g firebase-tools   # or: curl -sL https://firebase.tools | bash
firebase login
flutterfire configure
```

`flutterfire configure` asks which project and which platforms, then
**overwrites** `lib/firebase_options.dart` with real values and registers the
apps. It also writes `android/app/google-services.json`,
`ios/Runner/GoogleService-Info.plist`, and adds the `flutter` block to
`firebase.json`.

Verify:

```bash
grep -c "NOT YET CONFIGURED" lib/firebase_options.dart   # expect 0
dart analyze lib
```

## 3. Enable Anonymous auth

Console → **Build → Authentication → Get started → Sign-in method** →
**Anonymous** → Enable → Save.

The app is owner-only: no per-worker logins. Anonymous sign-in gives a durable
uid, and that uid **is** the `bizId` every document is filed under. Signing out
and back in on a fresh install creates a *new* uid and therefore a new empty
business, so don't sign out in normal use. Adding phone or Google sign-in later
via `linkWithCredential` keeps the same uid and the same data.

## 4. Deploy rules and indexes

```bash
firebase use --add            # pick the project you just created
firebase deploy --only firestore:rules,firestore:indexes
```

Indexes take a few minutes to build. Until they finish, cycle and audit-log
queries fail with a `failed-precondition` error naming the missing index.

Re-run this command after any change to `firestore.rules` or
`firestore.indexes.json`.

## 5. Android

Already correct in this repo — check only if you hit a build error:

- `android/app/build.gradle.kts` uses `minSdk = flutter.minSdkVersion`, which
  is **24** on this Flutter version. Firebase needs 23+. Nothing to change.
- `google-services.json` is placed by `flutterfire configure`. If you ever add
  it by hand it goes in `android/app/`, and the Gradle plugin must be declared:

  ```kotlin
  // android/settings.gradle.kts, in the plugins block
  id("com.google.gms.google-services") version "4.4.2" apply false

  // android/app/build.gradle.kts, in the plugins block
  id("com.google.gms.google-services")
  ```

Then:

```bash
flutter clean && flutter run
```

## 6. iOS

```bash
cd ios && pod install && cd ..
flutter run
```

- `GoogleService-Info.plist` must be added to the **Runner target in Xcode**
  (drag it into the project, tick "Copy items if needed"). Only copying the
  file into `ios/Runner/` on disk is not enough — Xcode will not bundle it and
  Firebase fails at startup.
- Deployment target is already `13.0`, which is the Firebase iOS SDK 11
  minimum. If CocoaPods complains, uncomment and set `platform :ios, '13.0'`
  at the top of `ios/Podfile`.

## 7. Wire it up

```dart
await FirebaseRepositories.initialize();            // enables offline persistence
final session = await firebaseSession().signIn();   // creates the business doc
final repos = FirebaseRepositories.forBusiness(session.bizId);
```

`initialize()` must run before `runApp` and before any Firestore object is
touched — `FirebaseFirestore.settings` can only be assigned once, before first
use, and that assignment is what turns on offline persistence.

## Local testing without a real project (optional)

```bash
firebase emulators:start --only auth,firestore
```

Ports are in `firebase.json` (auth 9099, Firestore 8080, UI 4000). Point the
app at them after `initialize()`:

```dart
FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8080);
await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
```

Use `10.0.2.2` instead of `localhost` on the Android emulator.

## Dev and prod share one database

Firestore only allows a second (named) database on the paid Blaze plan.
Rather than pay for that, dev and prod are kept apart by nesting everything
under `/env/{envId}/` - two more documents, `env/dev` and `env/prod`, inside
the one free default database. `firestore.rules` enforces the split (every
path and lookup is scoped to `envId`); nothing in one env can read or write
the other.

`envId` comes from `lib/src/data/firebase/environment.dart`, set at
build/run time:

```bash
flutter run --dart-define=ENV=dev     # or ENV=prod
```

Forgetting the flag defaults to `dev`, so a stray debug run can never write
into real business data. `env/dev` and `env/prod` are not created ahead of
time - they appear the first time something is written in that environment
(e.g. the first `signUpFirstAdmin`). To see them in the console immediately
instead, Firestore Database → **Start collection** → id `env` → add a
document with id `dev`, then another with id `prod` (any single field is
fine, it's never read).

## Schema reference

```
/env/{envId}/businesses/{bizId}                                     name, ownerUid, createdAt
/env/{envId}/businesses/{bizId}/settings/config                     BusinessSettings
/env/{envId}/businesses/{bizId}/workers/{workerId}                  Worker
/env/{envId}/businesses/{bizId}/workers/{workerId}/wages/{wageId}   Wage         (append-only)
/env/{envId}/businesses/{bizId}/attendance/{workerId}_{yyyyMMdd}    AttendanceEntry
/env/{envId}/businesses/{bizId}/attendance_log/{autoId}             AttendanceLog (append-only)
/env/{envId}/businesses/{bizId}/holidays/{yyyy-MM-dd}               Holiday
/env/{envId}/businesses/{bizId}/ledgers/{partyId}                   LedgerParty
/env/{envId}/businesses/{bizId}/ledgers/{partyId}/entries/{entryId} LedgerEntry
/env/{envId}/businesses/{bizId}/payrolls/{workerId}_{cycleKey}      PayrollResult
/env/{envId}/businesses/{bizId}/payroll_audit/{autoId}              payroll unlock audit
```

`payroll_audit` is an addition to the original schema: `unlock()` is an audited
admin override, and its record does not fit the `AttendanceLog` shape (no
status, no date key), so it gets its own append-only collection rather than
being forced into `attendance_log`.

`firestore.rules` carries a comment block explaining the access model and two
limitations rules cannot express — ledger balance consistency, and proving the
unlock audit row was written in the same commit as the unlock.
