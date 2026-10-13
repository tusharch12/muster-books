import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../models/business_settings.dart';
import '../../repositories/repositories.dart';
import '../auth_exceptions.dart';
import 'environment.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firebase Auth + Firestore backed [SessionRepository].
///
/// Email and password, not anonymous sign-in: this app now has two roles per
/// business, and a role needs a durable identity that survives a reinstall -
/// an anonymous uid survives nothing. See the class comment on
/// `SessionRepository` for the two ways in (sign up the first admin, or be
/// added by one).
///
/// `bizId` is **read from the signed-in user's document**, not derived from
/// the uid, with one exception: [signUpFirstAdmin] still mints `bizId` as the
/// new admin's own uid, so a business keeps a cheap, lookup-free identity for
/// its creator - it simply stops being a rule enforced for every account and
/// becomes a value stored once, on the first one.
class FirebaseSessionRepository implements SessionRepository {
  FirebaseSessionRepository({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    this.envId = environmentId,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final String envId;

  /// Reactive to **both** who is signed in and that uid's own `/users/{uid}`
  /// document - not just a one-off read at sign-in. Two things fall out of
  /// that:
  ///
  ///  * a role changed by an admin on another device is reflected here
  ///    without a sign-out and back in;
  ///  * a uid whose membership document has been deleted (see
  ///    [UserRepository.removeUser]) resolves to `null` the moment that
  ///    happens, not just the next time this stream happens to restart. A
  ///    signed-in uid with no document is signed out, never a guest with
  ///    reduced rights - see the "membership is the permission" note on
  ///    [AppUser].
  @override
  Stream<Session?> watchSession() => _auth.authStateChanges().asyncExpand((user) {
        if (user == null) return Stream.value(null);
        return FirestoreRefs.users(_db, envId: envId).doc(user.uid).snapshotsResilient().map((snap) {
          if (!snap.exists) return null;
          final appUser = AppUser.fromMap(snap.id, dataOf(snap));
          return Session(
            uid: appUser.id,
            bizId: appUser.bizId,
            role: appUser.role,
            displayName: appUser.name,
            email: appUser.email,
          );
        });
      });

  @override
  Future<Session> signUpFirstAdmin({
    required String email,
    required String password,
    required String name,
    String? businessName,
  }) async {
    final normalizedEmail = email.trim();
    final trimmedName = name.trim();

    UserCredential cred;
    try {
      cred = await _auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw _mapSignUpError(e);
    }

    final user = cred.user;
    if (user == null) {
      throw const InvalidCredentialsException('Could not create the account.');
    }

    // The new admin's own uid, per this class's comment - the one place
    // `bizId` is still derived rather than read back.
    final bizId = user.uid;
    final refs = FirestoreRefs(bizId, firestore: _db, envId: envId);
    final displayName = trimmedName.isEmpty ? normalizedEmail : trimmedName;
    final appUser = AppUser(
      id: user.uid,
      bizId: bizId,
      email: normalizedEmail,
      name: displayName,
      role: Role.admin,
    );

    // One batch: an auth account whose business or membership document
    // failed to write is an account that can sign in and see nothing, and a
    // business with no admin document is already the state
    // `checkKeepsAnAdmin` exists to prevent.
    WriteBatch bootstrapBatch() {
      final batch = _db.batch();
      batch.set(
        FirestoreRefs.users(_db, envId: envId).doc(user.uid),
        toFirestore({...appUser.toMap(), 'createdAt': serverNow(), 'updatedAt': serverNow()}),
      );
      batch.set(
        refs.business,
        toFirestore({
          'name': businessName?.trim().isNotEmpty == true
              ? businessName!.trim()
              : '$displayName\'s business',
          'ownerUid': user.uid,
          'createdAt': serverNow(),
        }),
      );
      batch.set(refs.settings, toFirestore(const BusinessSettings().toMap()));
      return batch;
    }

    // Right after `createUserWithEmailAndPassword` resolves, this first
    // write can race the auth token's propagation to the Firestore client
    // and fail with `permission-denied` even though the account is fine -
    // see `retryOnPermissionDenied`'s comment for the same race on a read.
    // Retrying (a *fresh* batch each time - a `WriteBatch` cannot be
    // recommitted after a failed attempt) covers the transient case. If
    // every retry still fails, delete the just-created Auth account instead
    // of leaving it behind: an account that exists in Auth but has no
    // business or membership document can never sign up again (the email is
    // taken) and can never sign in either (`signIn` throws
    // `NoMembershipException`) - stuck with no recovery path from inside the
    // app.
    try {
      await retryOnPermissionDenied(() => bootstrapBatch().commit());
    } on FirebaseException {
      await user.delete();
      rethrow;
    }

    return Session(
      uid: user.uid,
      bizId: bizId,
      role: Role.admin,
      displayName: displayName,
      email: normalizedEmail,
    );
  }

  @override
  Future<Session> signIn({required String email, required String password}) async {
    UserCredential cred;
    try {
      cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw _mapSignInError(e);
    }

    final user = cred.user;
    if (user == null) {
      throw const InvalidCredentialsException();
    }

    final doc = await retryOnPermissionDenied(
      () => FirestoreRefs.users(_db, envId: envId).doc(user.uid).get(),
    );
    if (!doc.exists) {
      // See the class comment on `UserRepository.removeUser`: a credential
      // that outlives its membership must resolve to signed out, not to a
      // session built from nothing.
      await _auth.signOut();
      throw const NoMembershipException();
    }

    final appUser = AppUser.fromMap(doc.id, dataOf(doc));
    return Session(
      uid: appUser.id,
      bizId: appUser.bizId,
      role: appUser.role,
      displayName: appUser.name,
      email: appUser.email,
    );
  }

  @override
  Future<void> signOut() => _auth.signOut();

  Exception _mapSignInError(FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
        return const AccountNotFoundException();
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-email':
        return const InvalidCredentialsException();
      case 'user-disabled':
        return const InvalidCredentialsException('This account has been disabled.');
      case 'network-request-failed':
        return const OfflineAuthException();
      default:
        return InvalidCredentialsException(e.message ?? 'Could not sign in.');
    }
  }

  Exception _mapSignUpError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return const EmailAlreadyInUseException();
      case 'weak-password':
        return const InvalidCredentialsException(
          'Choose a password of at least six characters.',
        );
      case 'invalid-email':
        return const InvalidCredentialsException('That email address looks wrong.');
      case 'network-request-failed':
        return const OfflineAuthException();
      default:
        return InvalidCredentialsException(e.message ?? 'Could not create the account.');
    }
  }
}
