// Exports are built off the device, so they are worth testing directly: a PDF
// that overflows its page throws at save time, and a CSV with a shifted column
// is worse than no CSV at all.

import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/data/fakes/fake_store.dart';
import 'package:flutter_app/src/providers/payroll_providers.dart';
import 'package:flutter_app/src/providers/repository_providers.dart';
import 'package:flutter_app/src/ui/muster/muster_export.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        fakeStoreProvider.overrideWithValue(FakeStore.seeded()),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<MusterData> loadMuster() {
    final key = CycleResolver(cycleStartDay: 1)
        .cycleKeyFor(dateOnly(DateTime.now()));
    return container.read(musterProvider(key).future);
  }

  test('the register fills in from the demo seed', () async {
    final data = await loadMuster();

    expect(data.rows, isNotEmpty);
    expect(data.days.length, data.cycle.dayCount);
    // Sunday is the seeded weekly off, so a month always has some.
    expect(data.weeklyOffKeys, isNotEmpty);
  });

  test('CSV has one column per day plus the totals', () async {
    final data = await loadMuster();
    final csv = MusterExport.buildCsv(data, businessName: 'Demo Works');
    final lines = csv.split('\r\n');

    final header = lines.firstWhere((l) => l.startsWith('Worker,'));
    final columns = header.split(',');
    expect(columns.length, data.days.length + 6);
    expect(columns.first, 'Worker');
    expect(columns.last, 'Not marked');

    // The legend has to explain the difference the whole app rests on.
    expect(csv, contains('never treated as absent'));
  });

  test('PDF renders without overflowing the page', () async {
    final data = await loadMuster();
    final bytes = await MusterExport.buildPdf(data, businessName: 'Demo Works');

    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('file names are safe and carry the cycle', () async {
    final data = await loadMuster();
    final stem = MusterExport.fileStem(data, 'Demo Works & Co.');

    expect(stem, contains(data.cycle.key));
    expect(stem, matches(RegExp(r'^[A-Za-z0-9\-]+$')));
  });
}
