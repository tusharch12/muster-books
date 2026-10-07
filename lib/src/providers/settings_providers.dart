import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/attendance_cycle.dart';
import '../models/attendance_entry.dart';
import '../models/business_settings.dart';
import 'repository_providers.dart';

/// An inclusive date window, used as a family key. Records give it structural
/// equality for free, so two widgets asking for the same window share one
/// subscription.
typedef DateRange = ({DateTime from, DateTime to});

final settingsStreamProvider = StreamProvider<BusinessSettings>(
  (ref) => ref.watch(settingsRepositoryProvider).watchSettings(),
);

/// Settings read synchronously. Policy defaults are safe and well-defined, so
/// the UI uses them for the one frame before the stream arrives rather than
/// showing a spinner on every screen.
final settingsProvider = Provider<BusinessSettings>((ref) {
  return ref.watch(settingsStreamProvider).valueOrNull ??
      const BusinessSettings();
});

final currencySymbolProvider = Provider<String>(
  (ref) => ref.watch(settingsProvider).currencySymbol,
);

final cycleResolverProvider = Provider<CycleResolver>(
  (ref) => CycleResolver(
    cycleStartDay: ref.watch(settingsProvider).cycleStartDay,
  ),
);

/// The cycle containing a given date, under the current settings.
final cycleForDateProvider = Provider.family<AttendanceCycle, DateTime>(
  (ref, date) => ref.watch(cycleResolverProvider).cycleFor(date),
);

/// Rebuilds a cycle from its `2026-10` key under the current settings.
///
/// Cycle keys travel between screens (and into exported file names) because
/// they are stable and comparable; [AttendanceCycle] itself has no value
/// equality and so must never be used as a provider family key.
AttendanceCycle cycleFromKey(String key, CycleResolver resolver) {
  final parts = key.split('-');
  final year = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
  final month = parts.length > 1 ? int.tryParse(parts[1]) : null;
  if (year == null || month == null) {
    return resolver.cycleFor(dateOnly(DateTime.now()));
  }
  // A cycle is keyed by the month it ends in, so probe a day that is always
  // inside it: the 1st for calendar cycles, the day before the start day
  // otherwise.
  final probe = resolver.cycleStartDay <= 1
      ? DateTime(year, month, 1)
      : DateTime(year, month, resolver.cycleStartDay - 1);
  return resolver.cycleFor(probe);
}

final cycleByKeyProvider = Provider.family<AttendanceCycle, String>(
  (ref, key) => cycleFromKey(key, ref.watch(cycleResolverProvider)),
);

/// Cycles the owner can pick from: this one and the previous eleven.
final recentCyclesProvider = Provider<List<AttendanceCycle>>((ref) {
  final resolver = ref.watch(cycleResolverProvider);
  final today = dateOnly(DateTime.now());
  // Mid-month probe: day 15 exists in every month and never rolls over, so
  // each step back lands on exactly one distinct cycle.
  return [
    for (var i = 0; i < 12; i++)
      resolver.cycleFor(DateTime(today.year, today.month - i, 15)),
  ];
});

final holidaysProvider = StreamProvider.family<List<Holiday>, DateRange>(
  (ref, range) => ref
      .watch(holidayRepositoryProvider)
      .watchHolidays(from: range.from, to: range.to),
);

/// Holidays keyed by `yyyy-MM-dd`, for O(1) lookups while drawing a register.
final holidayMapProvider = Provider.family<Map<String, Holiday>, DateRange>(
  (ref, range) {
    final list = ref.watch(holidaysProvider(range)).valueOrNull ?? const [];
    return {for (final h in list) dateKeyOf(h.date): h};
  },
);

/// Is this single day a declared holiday? Cheap enough to ask per day.
final holidayOnProvider = Provider.family<Holiday?, DateTime>((ref, date) {
  final d = dateOnly(date);
  final map = ref.watch(holidayMapProvider((from: d, to: d)));
  return map[dateKeyOf(d)];
});

/// Write side of settings and the holiday calendar.
final settingsControllerProvider = Provider<SettingsController>(
  (ref) => SettingsController(ref),
);

class SettingsController {
  const SettingsController(this._ref);

  final Ref _ref;

  Future<void> save(BusinessSettings settings) =>
      _ref.read(settingsRepositoryProvider).saveSettings(settings);

  Future<void> update(
    BusinessSettings Function(BusinessSettings current) change,
  ) {
    final current = _ref.read(settingsProvider);
    return save(change(current));
  }

  Future<void> addHoliday(DateTime date, String name) => _ref
      .read(holidayRepositoryProvider)
      .upsertHoliday(Holiday(date: dateOnly(date), name: name));

  Future<void> removeHoliday(DateTime date) =>
      _ref.read(holidayRepositoryProvider).deleteHoliday(date);
}
