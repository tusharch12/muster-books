import 'package:flutter/material.dart';
import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/data/fakes/seed_data.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/wage.dart';
import 'package:flutter_app/src/models/worker.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/ui/theme/app_theme.dart';
import 'package:flutter_app/src/ui/today/today_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tiny, fully deterministic seed for the Today screen tests.
///
/// The shipped demo seed depends on today's weekday and pre-marks a few
/// people, which is right for a demo and wrong for assertions. This one has no
/// weekly off, no holidays and nothing marked at all, so "nothing is marked"
/// is the starting state no matter which day the suite runs on.
SeedBundle todayTestSeed({DateTime? today}) {
  final now = dateOnly(today ?? DateTime.now());
  final joined = DateTime(now.year - 1, 1, 10);

  final workers = <Worker>[
    Worker(
      id: 'w1',
      name: 'Ramesh Kumar',
      wageType: WageType.monthly,
      joiningDate: joined,
      code: 'RK-01',
    ),
    Worker(
      id: 'w2',
      name: 'Suresh Yadav',
      wageType: WageType.daily,
      joiningDate: joined,
      code: 'SY-02',
    ),
    Worker(
      id: 'w3',
      name: 'Anita Devi',
      wageType: WageType.monthly,
      joiningDate: joined,
      code: 'AD-03',
    ),
    // Joins tomorrow: must not be markable today.
    Worker(
      id: 'w4',
      name: 'Pooja Sharma',
      wageType: WageType.monthly,
      joiningDate: now.add(const Duration(days: 1)),
      code: 'PS-04',
    ),
  ];

  return SeedBundle(
    settings: const BusinessSettings(
      weeklyOffDays: [],
      cycleStartDay: 1,
      allowBackdateDays: 7,
    ),
    workers: workers,
    wages: {
      for (final w in workers)
        w.id: [
          Wage(
            id: '${w.id}_wage1',
            wageType: w.wageType,
            amount: w.wageType == WageType.monthly ? 18000 : 650,
            effectiveFrom: w.joiningDate,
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

/// Pumps the Today screen over the deterministic seed and waits for the
/// repository streams to deliver their first snapshot.
///
/// [overrides] are appended after the store override, so a caller can add a
/// `sessionProvider` override (see `role_gating_test.dart`) without losing
/// the deterministic seed.
Future<FakeStore> pumpTodayScreen(
  WidgetTester tester, {
  List<Override> overrides = const [],
}) async {
  final store = FakeStore.fromSeed(todayTestSeed());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [fakeStoreProvider.overrideWithValue(store), ...overrides],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const TodayScreen(),
      ),
    ),
  );
  // Two frames: one for the widget tree, one for the first stream events.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  return store;
}
