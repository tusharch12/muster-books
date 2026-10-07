import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/business_settings.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';

/// Firebase Auth backed [SessionRepository].
///
/// This is an owner-only app: one person marks attendance for their own
/// workers, and there are no per-worker logins to manage. Anonymous sign-in is
/// therefore the whole auth story for now - it gives a durable uid (and so a
/// durable `bizId`) with no password for a site supervisor to forget.
///
/// Upgrading later is deliberately non-breaking: `linkWithCredential` on the
/// anonymous user keeps the same uid, so the business and all of its data stay
/// where they are when phone or Google sign-in is added.
class FirebaseSessionRepository implements SessionRepository {
  FirebaseSessionRepository({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  /// `bizId` is the owner's uid.
  ///
  /// Deriving it rather than storing it means the security rules can compare
  /// `request.auth.uid == bizId` directly, with no lookup document and so no
  /// read on every single rule evaluation.
  static String bizIdForUid(String uid) => uid;

  @override
  Stream<Session?> watchSession() => _auth.authStateChanges().map(
        (user) => user == null ? null : _sessionFor(user),
      );

  @override
  Future<Session> signIn() async {
    final user = _auth.currentUser ?? (await _auth.signInAnonymously()).user;
    if (user == null) {
      throw StateError('Anonymous sign-in returned no user.');
    }
    await _ensureBusiness(user);
    return _sessionFor(user);
  }

  @override
  Future<void> signOut() => _auth.signOut();

  Session _sessionFor(User user) => Session(
        uid: user.uid,
        bizId: bizIdForUid(user.uid),
        displayName: user.displayName,
      );

  /// Creates `/businesses/{bizId}` and a default `settings/config` on first
  /// sign-in.
  ///
  /// Both writes are conditional on the document being absent, so a returning
  /// user never has their business renamed or their payroll policy reset back
  /// to defaults. Uses `merge: true` so a concurrent writer (a second device
  /// signing in at the same moment) cannot clobber fields either.
  Future<void> _ensureBusiness(User user) async {
    final refs = FirestoreRefs(bizIdForUid(user.uid), firestore: _db);

    final biz = await getTolerant(refs.business);
    if (!biz.exists) {
      await refs.business.set(
        toFirestore({
          'name': user.displayName?.isNotEmpty == true
              ? user.displayName
              : 'My business',
          'ownerUid': user.uid,
          'createdAt': serverNow(),
        }),
        SetOptions(merge: true),
      );
    }

    final settings = await getTolerant(refs.settings);
    if (!settings.exists) {
      await refs.settings.set(
        toFirestore(const BusinessSettings().toMap()),
        SetOptions(merge: true),
      );
    }
  }
}
