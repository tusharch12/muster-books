import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/roles.dart';
import '../models/app_user.dart';
import 'repository_providers.dart';

/// Everyone in the signed-in business, for the users screen.
final usersStreamProvider = StreamProvider<List<AppUser>>(
  (ref) => ref.watch(userRepositoryProvider).watchUsers(),
);

/// Write side of user management. `changeRole` and `removeUser` both let
/// [LastAdminException] surface - the users screen shows [LastAdminException.message]
/// as-is rather than a generic error, per `UserRepository`'s class comment.
final userControllerProvider = Provider<UserController>(
  (ref) => UserController(ref),
);

class UserController {
  const UserController(this._ref);

  final Ref _ref;

  Future<AppUser> addUser({
    required String email,
    required String password,
    required String name,
    required Role role,
  }) =>
      _ref.read(userRepositoryProvider).addUser(
            email: email,
            password: password,
            name: name,
            role: role,
          );

  Future<void> changeRole(String uid, Role role) =>
      _ref.read(userRepositoryProvider).changeRole(uid, role);

  Future<void> removeUser(String uid) =>
      _ref.read(userRepositoryProvider).removeUser(uid);
}
