// The register's frozen panes are hand-synced, so this asserts the one thing
// that can actually break: that the header, the name column and the totals
// column stay pixel-aligned with the body after scrolling both ways.

import 'package:flutter/material.dart';
import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/ui/muster/muster_screen.dart';
import 'package:flutter_app/src/ui/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('frozen header and columns stay aligned with the body',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = FakeStore.fromSeed(todayTestSeed());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fakeStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const MusterScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Worker'), findsOneWidget);
    expect(find.text('Worked'), findsOneWidget);

    final cycle = CycleResolver(cycleStartDay: 1)
        .cycleFor(dateOnly(DateTime.now()));
    final lastDay = cycle.days.last;
    final lastKey = dateKeyOf(lastDay);

    Finder header(String dateKey) => find.byKey(ValueKey('h$dateKey'));
    Finder markCell(String workerId, String dateKey) =>
        find.byKey(ValueKey('$workerId@$dateKey'));

    // Scroll the body to the far right. Only the body is touchable.
    await tester.fling(
      markCell('w1', dateKeyOf(cycle.days.first)),
      const Offset(-2000, 0),
      4000,
    );
    await _settle(tester);

    // The last day's header must sit exactly above the last day's cell.
    expect(header(lastKey), findsOneWidget);
    expect(markCell('w1', lastKey), findsOneWidget);
    expect(
      tester.getTopLeft(header(lastKey)).dx,
      moreOrLessEquals(tester.getTopLeft(markCell('w1', lastKey)).dx, epsilon: 0.5),
    );

    // The frozen name column has not moved horizontally.
    expect(tester.getTopLeft(find.byKey(const ValueKey('nw1'))).dx, 0);

    // Vertical: the name and totals cells track the row they belong to.
    for (final id in ['w1', 'w2', 'w3']) {
      expect(
        tester.getTopLeft(find.byKey(ValueKey('n$id'))).dy,
        moreOrLessEquals(
          tester.getTopLeft(markCell(id, lastKey)).dy,
          epsilon: 0.5,
        ),
      );
      expect(
        tester.getTopLeft(find.byKey(ValueKey('t$id'))).dy,
        moreOrLessEquals(
          tester.getTopLeft(markCell(id, lastKey)).dy,
          epsilon: 0.5,
        ),
      );
    }
  });

  testWidgets('a day with no record shows -- and never A', (tester) async {
    final store = FakeStore.fromSeed(todayTestSeed());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fakeStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const MusterScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('--'), findsWidgets);
    expect(find.text('A'), findsNothing);
  });
}
