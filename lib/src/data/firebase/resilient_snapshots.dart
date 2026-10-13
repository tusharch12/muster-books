import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// How long to wait before each retry - the auth token has to make it all
/// the way from Firebase Auth to the Firestore client, and on a device also
/// busy bringing up Play Services (ProviderInstaller, phenotype flags, the
/// rest of the cold-start noise) that can take longer than a single short
/// delay covers. Five attempts spaced out like this span about eight
/// seconds total, matching roughly how long it takes a person to notice the
/// error and tap "Try again" by hand - this just does that automatically.
const _retryDelays = [
  Duration(milliseconds: 400),
  Duration(milliseconds: 800),
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
];

/// Retries a snapshot listener, with backoff, if its first event is a
/// `permission-denied` - the auth-token-propagation race described on
/// `AuthGate`'s class comment (right after sign-in or cold start, Firebase
/// Auth can report a session a beat before Firestore's client has the token
/// to back it up). Every live listener in the app is exposed to this the
/// moment it starts watching, not just the session watcher - hence one
/// shared wrapper rather than fixing it call site by call site. A later
/// error, or a `permission-denied` that outlasts every retry in
/// [_retryDelays], passes through unchanged.
Stream<T> _resilient<T>(Stream<T> Function() listen) {
  late StreamController<T> controller;
  StreamSubscription<T>? sub;
  var attempt = 0;

  void start() {
    sub = listen().listen(
      controller.add,
      onError: (Object e, StackTrace st) {
        final delay = attempt < _retryDelays.length ? _retryDelays[attempt] : null;
        if (delay != null && e is FirebaseException && e.code == 'permission-denied') {
          attempt++;
          sub?.cancel();
          Future.delayed(delay, start);
        } else {
          controller.addError(e, st);
        }
      },
      onDone: controller.close,
    );
  }

  controller = StreamController<T>(
    onListen: start,
    onCancel: () => sub?.cancel(),
  );
  return controller.stream;
}

extension ResilientDocSnapshots<T extends Object?> on DocumentReference<T> {
  /// Drop-in replacement for [snapshots] that survives the auth-token race -
  /// see this file's top comment.
  Stream<DocumentSnapshot<T>> snapshotsResilient() =>
      _resilient<DocumentSnapshot<T>>(() => snapshots());
}

extension ResilientQuerySnapshots<T extends Object?> on Query<T> {
  /// Drop-in replacement for [snapshots] that survives the auth-token race -
  /// see this file's top comment.
  Stream<QuerySnapshot<T>> snapshotsResilient() =>
      _resilient<QuerySnapshot<T>>(() => snapshots());
}

/// [Future]-based counterpart to [_resilient], for a one-shot read or write
/// instead of a live listener - `FirebaseSessionRepository.signIn` and
/// `.signUpFirstAdmin` hit the same auth-token race on their very first
/// Firestore call right after `signInWithEmailAndPassword` /
/// `createUserWithEmailAndPassword` resolves. Retries [attempt] with the
/// same backoff as [_resilient]; the final attempt's failure (of any kind)
/// propagates normally.
Future<T> retryOnPermissionDenied<T>(Future<T> Function() attempt) async {
  for (final delay in _retryDelays) {
    try {
      return await attempt();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      await Future.delayed(delay);
    }
  }
  return attempt();
}
