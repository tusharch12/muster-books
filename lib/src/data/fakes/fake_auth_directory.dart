import 'package:collection/collection.dart';

import '../../core/admin_guard.dart';
import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../repositories/repositories.dart';
import '../auth_exceptions.dart';
import 'fake_store.dart';

/// One email+password credential, kept separately from [AppUser].
///
/// Mirrors the real split: Firebase Auth owns the credential, Firestore owns
/// the membership document. Keeping them apart here too is what lets
/// [FakeAuthDirectory.removeUser] delete only the membership and leave the
/// credential authenticatable - exactly the constraint `AppUser`'s class
/// comment describes for the real backend.
class _FakeAccount {
  _FakeAccount({required this.uid, required this.email, required this.password});

  final String uid;
  final String email;
  final String password;
}

/// In-memory stand-in for "Firebase Auth plus the top-level `/users`
/// collection".
///
/// A single instance is shared by [FakeSessionRepository] and
/// [FakeUserRepository] (via the same provider), because in the real app both
/// read and write the same uid-keyed collection - a role changed by one must
/// be visible to the other immediately, including to whichever session is
/// currently signed in.
class FakeAuthDirectory {
  FakeAuthDirectory();

  final List<_FakeAccount> _accounts = [];
  final List<AppUser> _users = [];
  String? _currentUid;

  /// Fires on every sign-in, sign-out, and user-list change, so
  /// [watchSession] and [watchUsers] can re-read and re-emit.
  final _tick = Tick();

  /// Seeds demo accounts directly, bypassing password hashing and the
  /// uniqueness checks real sign-up goes through - this is fixture data, not
  /// a code path under test.
  void seed(Iterable<({String uid, String email, String password, AppUser user})> entries) {
    for (final e in entries) {
      _accounts.add(_FakeAccount(uid: e.uid, email: _normalize(e.email), password: e.password));
      _users.add(e.user);
    }
  }

  static String _normalize(String email) => email.trim().toLowerCase();

  AppUser? get _currentUser =>
      _currentUid == null ? null : _users.firstWhereOrNull((u) => u.id == _currentUid);

  Session? _sessionNow() {
    final u = _currentUser;
    if (u == null) return null;
    return Session(uid: u.id, bizId: u.bizId, role: u.role, displayName: u.name, email: u.email);
  }

  Stream<Session?> watchSession() => _tick.watch(_sessionNow);

  Future<Session> signUpFirstAdmin({
    required String email,
    required String password,
    required String name,
    String? businessName,
  }) async {
    final normalized = _normalize(email);
    if (_accounts.any((a) => a.email == normalized)) {
      throw const EmailAlreadyInUseException();
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final uid = 'u$stamp';
    final bizId = 'biz_$stamp';
    final trimmedName = name.trim();
    final user = AppUser(
      id: uid,
      bizId: bizId,
      email: normalized,
      name: trimmedName.isEmpty ? normalized : trimmedName,
      role: Role.admin,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _accounts.add(_FakeAccount(uid: uid, email: normalized, password: password));
    _users.add(user);
    _currentUid = uid;
    _tick.bump();
    return _sessionNow()!;
  }

  Future<Session> signIn({required String email, required String password}) async {
    final normalized = _normalize(email);
    final account = _accounts.firstWhereOrNull((a) => a.email == normalized);
    if (account == null) throw const AccountNotFoundException();
    if (account.password != password) throw const InvalidCredentialsException();
    final user = _users.firstWhereOrNull((u) => u.id == account.uid);
    if (user == null) throw const NoMembershipException();
    _currentUid = account.uid;
    _tick.bump();
    return _sessionNow()!;
  }

  Future<void> signOut() async {
    _currentUid = null;
    _tick.bump();
  }

  List<AppUser> usersFor(String bizId) =>
      _users.where((u) => u.bizId == bizId).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Stream<List<AppUser>> watchUsers(String bizId) =>
      _tick.watch(() => usersFor(bizId));

  Future<AppUser> addUser({
    required String bizId,
    required String email,
    required String password,
    required String name,
    required Role role,
  }) async {
    final normalized = _normalize(email);
    if (_accounts.any((a) => a.email == normalized)) {
      throw const EmailAlreadyInUseException();
    }
    final uid = 'u${DateTime.now().microsecondsSinceEpoch}';
    final user = AppUser(
      id: uid,
      bizId: bizId,
      email: normalized,
      name: name.trim(),
      role: role,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _accounts.add(_FakeAccount(uid: uid, email: normalized, password: password));
    _users.add(user);
    _tick.bump();
    return user;
  }

  Future<void> changeRole(String bizId, String uid, Role role) async {
    final list = usersFor(bizId);
    checkKeepsAnAdmin(list, ProposedUserChange.roleChange(uid, role));
    final i = _users.indexWhere((u) => u.id == uid && u.bizId == bizId);
    if (i < 0) return;
    _users[i] = _users[i].copyWith(role: role, updatedAt: DateTime.now());
    _tick.bump();
  }

  /// Deletes the membership document only - never the credential in
  /// [_accounts] - so a removed uid's auth account still authenticates and
  /// resolves to no session, matching the real backend's constraint.
  Future<void> removeUser(String bizId, String uid) async {
    final list = usersFor(bizId);
    checkKeepsAnAdmin(list, ProposedUserChange.removal(uid));
    _users.removeWhere((u) => u.id == uid && u.bizId == bizId);
    _tick.bump();
  }
}
