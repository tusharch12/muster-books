import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../core/admin_guard.dart';
import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../repositories/repositories.dart';
import '../auth_exceptions.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore+Auth [UserRepository] for one business.
///
/// ## Isolating [addUser] from the admin's own session
///
/// `createUserWithEmailAndPassword` signs in as the account it just created,
/// replacing whoever was signed in before the call - exactly the problem the
/// interface's doc comment on [addUser] warns about. This implementation
/// takes the secondary-`FirebaseApp` option it suggests, and splits the work
/// so each half runs under the auth identity that is actually allowed to do
/// it:
///
///  1. A throwaway [FirebaseApp], used **only** to call
///     `createUserWithEmailAndPassword` and mint the new person's auth
///     credential. Its own notion of "who is signed in" is never touched -
///     the admin's primary [FirebaseAuth] instance does not even know this
///     app exists - and it is deleted immediately after, in a `finally`, so
///     nothing about it outlives this one call.
///  2. The new person's `/users/{uid}` document is then written through the
///     **primary**, admin-authenticated [FirebaseFirestore] instance, not the
///     secondary app's. This is deliberate and is the actual security
///     boundary: the write is authorised because the caller is a verified
///     admin of this `bizId` (see the rules note below), not because the
///     brand-new account happens to be self-writing its own document. Doing
///     it the other way - write while signed in as the secondary app's new
///     user - would mean the rule allowing it is "anyone may create their own
///     `/users/{uid}` document with any `bizId` and any `role`", which hands
///     out admin of an arbitrary business to a stranger with no invitation at
///     all.
///
/// **Security rules this relies on, not yet written** (flagged, not
/// implemented here - out of this change's scope):
/// `/users/{uid}` should allow `create` when the requester's own
/// `/users/{request.auth.uid}` document has `role == 'admin'` and
/// `bizId == request.resource.data.bizId`, and otherwise allow nothing but a
/// user reading or updating their own single document. `getUsers`/`watchUsers`
/// additionally need a `list` rule restricted to `bizId == request.auth`'s own
/// `bizId` - the Firestore emulator will allow the query locally with no
/// rules file at all, so this is easy to miss until a real project is
/// connected.
class FirebaseUserRepository implements UserRepository {
  FirebaseUserRepository(this._refs);

  final FirestoreRefs _refs;

  String get bizId => _refs.bizId;
  FirebaseFirestore get _db => _refs.db;

  Query<Map<String, dynamic>> get _query => FirestoreRefs.users(_db, envId: _refs.envId)
      .where('bizId', isEqualTo: bizId)
      .orderBy('name');

  List<AppUser> _toUsers(QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs.map((d) => AppUser.fromMap(d.id, d.data())).toList(growable: false);

  @override
  Stream<List<AppUser>> watchUsers() => _query.snapshotsResilient().map(_toUsers);

  @override
  Future<List<AppUser>> getUsers() async {
    final snap = await queryTolerant(_query);
    return _toUsers(snap);
  }

  @override
  Future<AppUser> addUser({
    required String email,
    required String password,
    required String name,
    required Role role,
  }) async {
    final normalizedEmail = email.trim();
    final secondaryApp = await Firebase.initializeApp(
      name: 'addUser-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    try {
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      UserCredential cred;
      try {
        cred = await secondaryAuth.createUserWithEmailAndPassword(
          email: normalizedEmail,
          password: password,
        );
      } on FirebaseAuthException catch (e) {
        throw _mapCreateError(e);
      }
      final uid = cred.user?.uid;
      if (uid == null) {
        throw const InvalidCredentialsException('Could not create the account.');
      }

      final appUser = AppUser(
        id: uid,
        bizId: bizId,
        email: normalizedEmail,
        name: name.trim(),
        role: role,
      );
      // Written through the primary, admin-authenticated Firestore instance -
      // see the class comment above for why that matters.
      await FirestoreRefs.users(_db, envId: _refs.envId).doc(uid).set(
            toFirestore({
              ...appUser.toMap(),
              'createdAt': serverNow(),
              'updatedAt': serverNow(),
            }),
          );
      return appUser;
    } finally {
      await secondaryApp.delete();
    }
  }

  @override
  Future<void> changeRole(String uid, Role role) async {
    // KNOWN LIMITATION: the admin-count check below reads the user list
    // immediately before the write, rather than inside the same atomic unit
    // as it. `Transaction.get` in the Flutter plugin only accepts a single
    // `DocumentReference`, not a `Query`, so the admin-count read this guard
    // needs cannot be folded into one transaction with the write the way
    // `UserRepository`'s class comment asks for. A second admin being
    // demoted on another device in the gap between the read and the write
    // could still race this. Closing it properly needs either a Cloud
    // Function maintaining an atomic `adminCount` field on the business
    // document (a single-document read/write, which *is* transactable), or
    // moving this check server-side entirely. Flagged for the tech lead
    // rather than worked around with a client-side retry loop that cannot
    // actually close the gap.
    final users = await getUsers();
    checkKeepsAnAdmin(users, ProposedUserChange.roleChange(uid, role));
    await FirestoreRefs.users(_db, envId: _refs.envId).doc(uid).set(
          toFirestore({'role': role.code, 'updatedAt': serverNow()}),
          SetOptions(merge: true),
        );
  }

  @override
  Future<void> removeUser(String uid) async {
    // Same residual race as `changeRole` above - see its comment.
    final users = await getUsers();
    checkKeepsAnAdmin(users, ProposedUserChange.removal(uid));
    // Deletes the membership document only. A client cannot delete another
    // person's Firebase Auth credential, so it may still authenticate
    // afterwards - `FirebaseSessionRepository.watchSession` and `.signIn`
    // both treat that as signed out, never as reduced-rights access. See the
    // "membership is the permission" note on `AppUser`.
    await FirestoreRefs.users(_db, envId: _refs.envId).doc(uid).delete();
  }

  Exception _mapCreateError(FirebaseAuthException e) {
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
