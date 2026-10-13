import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/repository_providers.dart';
import '../common/state_views.dart';
import '../shell/app_shell.dart';
import 'login_screen.dart';

/// The whole app's front door.
///
/// Watches [sessionProvider] and shows exactly one of three things: a loading
/// spinner on the very first frame, the login screen for a null session, or
/// [AppShell] for a real one. Nothing downstream of here ever has to ask
/// "am I signed in" - only "what may I do", via `roleProvider` - because a
/// null session never reaches a gated screen in the first place. See the
/// comment on `roleProvider`'s fallback for why that distinction matters.
///
/// [sessionProvider]'s underlying stream already retries a cold-start
/// auth-token race on its own (`FirestoreRefs.users(...).snapshotsResilient()`
/// - see `resilient_snapshots.dart`), the same way every other live Firestore
/// listener in the app does. This gate only has to handle whatever is left
/// after that: a null session, or an error that didn't resolve itself.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(sessionProvider);

    return switch (sessionAsync) {
      AsyncError(:final error) => Scaffold(
          body: ErrorState(
            message: 'Could not check who is signed in.\n$error',
            onRetry: () => ref.invalidate(sessionProvider),
          ),
        ),
      AsyncLoading() when !sessionAsync.hasValue => const Scaffold(
          body: LoadingState(message: 'Starting up'),
        ),
      AsyncValue(:final value) when value == null => const LoginScreen(),
      _ => const AppShell(),
    };
  }
}
