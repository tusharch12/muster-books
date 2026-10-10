import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/data/firebase/firebase_repositories.dart';
import 'src/providers/repository_providers.dart';
import 'src/ui/app.dart';

/// Entry point.
///
/// Runs against the real Firestore project (`muster-books`, see
/// `lib/firebase_options.dart` and `docs/firebase-setup.md`), namespaced
/// under `/env/dev` by default - see `environment.dart`. A release build
/// adds `--dart-define=ENV=prod` to write into the production namespace
/// instead; forgetting the flag is safe by design; it falls back to `dev`,
/// never to writing real business data from a debug run.
///
/// `FirebaseRepositories.initialize()` must run before any Firestore object
/// is touched - it turns on offline persistence, which is what lets
/// attendance still be marked at a site with no signal. `firebaseOverrides()`
/// (in `repository_providers.dart`) is the one place that points every
/// bizId-scoped repository at Firestore instead of the in-memory fakes; nothing
/// here re-derives that wiring.
///
/// To run against the fakes instead (no network, no Firebase project needed -
/// useful for UI work or when offline): comment out the two lines below and
/// pass no `overrides` to `ProviderScope`. The demo seed in
/// `data/fakes/seed_data.dart` prints two working credentials, one admin and
/// one normal user.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseRepositories.initialize();

  runApp(
    ProviderScope(
      overrides: firebaseOverrides(),
      child: const AttendanceApp(),
    ),
  );
}
