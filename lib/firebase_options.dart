// =============================================================================
// TEMPLATE - NOT YET CONFIGURED
// =============================================================================
//
// This file is normally GENERATED. Replace it wholesale by running, from the
// project root:
//
//     dart pub global activate flutterfire_cli
//     flutterfire configure
//
// That writes a real `lib/firebase_options.dart` for your own Firebase project
// and overwrites everything below. See `docs/firebase-setup.md`.
//
// The placeholders here are obviously fake on purpose - no plausible-looking
// API keys - and every platform getter throws a descriptive [UnsupportedError]
// at runtime while they are still in place. The file compiles and analyzes
// clean so the rest of the app can be built and unit-tested before anyone has
// a Firebase project.
// =============================================================================

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Default [FirebaseOptions] for the current platform.
///
/// `flutterfire configure` replaces this class with one carrying your real
/// project's values. Until then every accessor throws.
class DefaultFirebaseOptions {
  const DefaultFirebaseOptions._();

  /// Whether this file holds real project values.
  ///
  /// `false` while the template is in place, so a caller can show a setup
  /// screen instead of letting [currentPlatform] throw. `flutterfire
  /// configure` does not emit this field, so treat a compile error on it as
  /// the signal that configuration has happened and the check can be deleted.
  static const bool isConfigured = false;

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions: Firebase is not configured for Linux. '
          'Re-run `flutterfire configure` and include the linux platform, or '
          'run the app on Android, iOS, web, macOS or Windows.',
        );
      case TargetPlatform.fuchsia:
        throw UnsupportedError(
          'DefaultFirebaseOptions: Firebase has no Fuchsia support.',
        );
    }
  }

  // --- TODO: replace with flutterfire configure output -----------------------

  static FirebaseOptions get web => _notConfigured('web');

  static FirebaseOptions get android => _notConfigured('android');

  static FirebaseOptions get ios => _notConfigured('ios');

  static FirebaseOptions get macos => _notConfigured('macos');

  static FirebaseOptions get windows => _notConfigured('windows');

  // ---------------------------------------------------------------------------

  /// What a real generated entry looks like, kept as a reference so the shape
  /// is obvious when filling this in by hand (prefer the CLI):
  ///
  /// ```dart
  /// static const FirebaseOptions android = FirebaseOptions(
  ///   apiKey: '...',
  ///   appId: '1:000000000000:android:0000000000000000000000',
  ///   messagingSenderId: '000000000000',
  ///   projectId: 'your-project-id',
  ///   storageBucket: 'your-project-id.firebasestorage.app',
  /// );
  /// ```
  static Never _notConfigured(String platform) {
    throw UnsupportedError(
      'Firebase is not configured for $platform yet.\n'
      '\n'
      'lib/firebase_options.dart is still the checked-in TEMPLATE. To fix:\n'
      '\n'
      '  1. Create a Firebase project at https://console.firebase.google.com\n'
      '  2. dart pub global activate flutterfire_cli\n'
      '  3. flutterfire configure        # run from the project root\n'
      '\n'
      'Step 3 regenerates this file with your project\'s real values. Full '
      'instructions, including enabling Anonymous auth and deploying the '
      'Firestore rules and indexes, are in docs/firebase-setup.md.',
    );
  }
}
