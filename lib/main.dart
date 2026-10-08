import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/ui/app.dart';

/// Entry point.
///
/// The app runs entirely on in-memory fakes today - no Firebase project, no
/// network, and nobody is signed in until the login screen is used (the demo
/// seed in `data/fakes/seed_data.dart` prints two working credentials, one
/// admin and one normal user). The Firestore implementations are introduced
/// by overriding the repository providers here, and no widget changes:
///
/// ```dart
/// await FirebaseRepositories.initialize();
/// runApp(
///   ProviderScope(
///     overrides: [
///       fakeStoreProvider.overrideWith((ref) => throw UnimplementedError()),
///       sessionRepositoryProvider.overrideWithValue(firebaseSession()),
///       // workerRepositoryProvider, userRepositoryProvider and the rest are
///       // bizId-scoped, so they are easiest to override together once a
///       // session exists - see FirebaseRepositories.forBusiness and the
///       // class comment on sessionRepositoryProvider for why session comes
///       // first.
///     ],
///     child: const AttendanceApp(),
///   ),
/// );
/// ```
void main() {
  runApp(
    const ProviderScope(
      child: AttendanceApp(),
    ),
  );
}
