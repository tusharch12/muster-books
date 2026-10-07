/// Date coercion used by every `fromMap`.
///
/// Models deliberately do not import `cloud_firestore`, so they can be built
/// and tested against plain maps and in-memory fakes. A Firestore `Timestamp`
/// still arrives here, and is handled through its `toDate()` without the
/// models taking a dependency on the SDK.
DateTime? asDateOrNull(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  if (v is String) return DateTime.tryParse(v);
  try {
    return (v as dynamic).toDate() as DateTime;
  } catch (_) {
    return null;
  }
}

DateTime asDate(Object? v) =>
    asDateOrNull(v) ??
    (throw ArgumentError.value(v, 'v', 'Not convertible to DateTime'));

double asDouble(Object? v, [double fallback = 0]) => switch (v) {
      null => fallback,
      final num n => n.toDouble(),
      final String s => double.tryParse(s) ?? fallback,
      _ => fallback,
    };

int asInt(Object? v, [int fallback = 0]) => switch (v) {
      null => fallback,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? fallback,
      _ => fallback,
    };

bool asBool(Object? v, [bool fallback = false]) => switch (v) {
      null => fallback,
      final bool b => b,
      _ => fallback,
    };
