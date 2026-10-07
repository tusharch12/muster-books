import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/ui/app.dart';

/// Entry point.
///
/// The app runs entirely on in-memory fakes today - no Firebase project, no
/// network. The Firestore implementations are introduced by overriding the
/// repository providers here, and no widget changes:
///
/// ```dart
/// runApp(
///   ProviderScope(
///     overrides: [
///       fakeStoreProvider.overrideWith((ref) => throw UnimplementedError()),
///       workerRepositoryProvider.overrideWithValue(FirestoreWorkerRepository(...)),
///       // ... one line per repository, plus payrollSourceProvider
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
