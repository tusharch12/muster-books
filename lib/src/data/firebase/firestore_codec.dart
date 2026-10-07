/// The write-side half of the date boundary.
///
/// The models in `lib/src/models` deliberately do not import
/// `cloud_firestore`: they emit plain `DateTime` from `toMap()` and coerce a
/// duck-typed `toDate()` back on read (see `models/converters.dart`). That
/// keeps them testable against in-memory fakes, but it means *this* layer owns
/// the other direction - turning `DateTime` into [Timestamp] before anything
/// reaches the wire.
///
/// Every write in this package goes through [toFirestore]. Nothing calls
/// `.set()` with a raw `model.toMap()`.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

/// Recursively converts a model map for Firestore.
///
/// `DateTime` becomes [Timestamp]; nested maps and lists are walked so a
/// future nested date is handled too. [FieldValue] sentinels (such as
/// [FieldValue.serverTimestamp]) pass through untouched, which is what lets
/// [serverNow] be dropped straight into a model map.
Map<String, Object?> toFirestore(Map<String, Object?> map) => {
      for (final e in map.entries) e.key: encodeValue(e.value),
    };

/// Single-value form of [toFirestore].
Object? encodeValue(Object? value) {
  if (value is DateTime) return Timestamp.fromDate(value);
  if (value is Map) {
    return <String, Object?>{
      for (final e in value.entries) e.key.toString(): encodeValue(e.value),
    };
  }
  if (value is Iterable) {
    return value.map(encodeValue).toList(growable: false);
  }
  // Sentinels (FieldValue), primitives, GeoPoint, DocumentReference, null.
  return value;
}

/// [Timestamp] for a `DateTime`, or null for null.
Timestamp? tsOrNull(DateTime? date) =>
    date == null ? null : Timestamp.fromDate(date);

/// [Timestamp] for a `DateTime`.
Timestamp ts(DateTime date) => Timestamp.fromDate(date);

/// Server-stamped "now", for audit fields.
///
/// Preferred over a device `DateTime.now()` on `createdAt` / `changedAt` /
/// `lockedAt`: a site phone with a wrong clock would otherwise be able to
/// backdate an audit record. Resolves on the server when a queued offline
/// write finally lands.
Object serverNow() => FieldValue.serverTimestamp();

/// The map a document snapshot carries, in the `Object?` shape the models'
/// `fromMap` constructors expect.
Map<String, Object?> dataOf(DocumentSnapshot<Map<String, dynamic>> snap) =>
    snap.data() ?? const <String, Object?>{};

/// Reads a document tolerating a cold network.
///
/// A plain `get()` already falls back to the local cache when offline, but it
/// throws `unavailable` when the document has never been cached. Callers that
/// need the *previous* value of a document in order to audit a change use this
/// so a site with no signal degrades to "read what we have" instead of
/// failing the write outright.
Future<DocumentSnapshot<Map<String, dynamic>>> getTolerant(
  DocumentReference<Map<String, dynamic>> ref,
) async {
  try {
    return await ref.get();
  } on FirebaseException catch (_) {
    return ref.get(const GetOptions(source: Source.cache));
  }
}

/// Query form of [getTolerant].
Future<QuerySnapshot<Map<String, dynamic>>> queryTolerant(
  Query<Map<String, dynamic>> query,
) async {
  try {
    return await query.get();
  } on FirebaseException catch (_) {
    return query.get(const GetOptions(source: Source.cache));
  }
}
