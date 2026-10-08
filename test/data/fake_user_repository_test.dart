// End-to-end proof that the last-admin guard is actually wired into the data
// layer, not just correct in isolation (see `core/admin_guard_test.dart` for
// the pure-function version of these same cases). Also covers the sign-in
// flows `FakeAuthDirectory` is responsible for modelling.

import 'package:flutter_app/src/core/admin_guard.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/data/auth_exceptions.dart';
import 'package:flutter_app/src/data/fakes/fake_auth_directory.dart';
import 'package:flutter_app/src/data/fakes/fake_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sign-in and sign-up', () {
    test('signUpFirstAdmin creates a fresh business and signs in as admin',
        () async {
      final directory = FakeAuthDirectory();
      final session = await directory.signUpFirstAdmin(
        email: 'new.owner@example.com',
        password: 'password1',
        name: 'New Owner',
      );

      expect(session.role, Role.admin);
      expect(session.uid, isNotEmpty);
      expect(session.bizId, isNotEmpty);
    });

    test('signUpFirstAdmin refuses an email that already has an account',
        () async {
      final directory = FakeAuthDirectory();
      await directory.signUpFirstAdmin(
        email: 'dup@example.com',
        password: 'password1',
        name: 'First',
      );

      expect(
        () => directory.signUpFirstAdmin(
          email: 'dup@example.com',
          password: 'password2',
          name: 'Second',
        ),
        throwsA(isA<EmailAlreadyInUseException>()),
      );
    });

    test('signIn resolves the role from the stored membership', () async {
      final directory = FakeAuthDirectory();
      await directory.signUpFirstAdmin(
        email: 'owner@example.com',
        password: 'secret1',
        name: 'Owner',
      );
      await directory.signOut();

      final session = await directory.signIn(
        email: 'OWNER@example.com', // case-insensitive, like Firebase Auth
        password: 'secret1',
      );
      expect(session.role, Role.admin);
    });

    test('signIn with an unknown email throws AccountNotFoundException',
        () async {
      final directory = FakeAuthDirectory();
      expect(
        () => directory.signIn(email: 'nobody@example.com', password: 'x'),
        throwsA(isA<AccountNotFoundException>()),
      );
    });

    test('signIn with the wrong password throws InvalidCredentialsException',
        () async {
      final directory = FakeAuthDirectory();
      await directory.signUpFirstAdmin(
        email: 'owner2@example.com',
        password: 'correct1',
        name: 'Owner',
      );
      await directory.signOut();

      expect(
        () => directory.signIn(email: 'owner2@example.com', password: 'wrong'),
        throwsA(isA<InvalidCredentialsException>()),
      );
    });

    test(
        'a removed member can still authenticate but resolves to no '
        'membership, never a reduced-rights guest', () async {
      final directory = FakeAuthDirectory();
      final admin = await directory.signUpFirstAdmin(
        email: 'admin3@example.com',
        password: 'password1',
        name: 'Admin',
      );
      final added = await directory.addUser(
        bizId: admin.bizId,
        email: 'member3@example.com',
        password: 'password2',
        name: 'Member',
        role: Role.user,
      );
      await directory.removeUser(admin.bizId, added.id);
      await directory.signOut();

      expect(
        () => directory.signIn(email: 'member3@example.com', password: 'password2'),
        throwsA(isA<NoMembershipException>()),
      );
    });
  });

  group('the last-admin guard, wired end to end through FakeUserRepository',
      () {
    late FakeAuthDirectory directory;
    late FakeUserRepository repo;
    late String bizId;
    late String soleAdminUid;

    setUp(() async {
      directory = FakeAuthDirectory();
      final admin = await directory.signUpFirstAdmin(
        email: 'sole.admin@example.com',
        password: 'password1',
        name: 'Sole Admin',
      );
      bizId = admin.bizId;
      soleAdminUid = admin.uid;
      repo = FakeUserRepository(directory, bizId: bizId);
    });

    test('removing the only admin is refused', () async {
      expect(
        () => repo.removeUser(soleAdminUid),
        throwsA(isA<LastAdminException>()),
      );
      // ...and nothing was actually removed.
      final users = await repo.getUsers();
      expect(users, hasLength(1));
    });

    test('demoting the only admin to a normal user is refused', () async {
      expect(
        () => repo.changeRole(soleAdminUid, Role.user),
        throwsA(isA<LastAdminException>()),
      );
      final users = await repo.getUsers();
      expect(users.single.role, Role.admin);
    });

    test('adding a second admin allows the first to be removed', () async {
      final second = await repo.addUser(
        email: 'second.admin@example.com',
        password: 'password2',
        name: 'Second Admin',
        role: Role.admin,
      );

      await repo.removeUser(soleAdminUid);

      final users = await repo.getUsers();
      expect(users.single.id, second.id);
    });

    test('adding a normal user, then promoting and demoting them, works',
        () async {
      final normal = await repo.addUser(
        email: 'normal@example.com',
        password: 'password2',
        name: 'Normal',
        role: Role.user,
      );

      await repo.changeRole(normal.id, Role.admin);
      expect((await repo.getUsers()).where((u) => u.isAdmin), hasLength(2));

      // Now that there are two admins, demoting the original one is fine.
      await repo.changeRole(soleAdminUid, Role.user);
      final users = await repo.getUsers();
      expect(users.firstWhere((u) => u.id == soleAdminUid).role, Role.user);
      expect(users.firstWhere((u) => u.id == normal.id).role, Role.admin);
    });

    test('addUser refuses a duplicate email', () async {
      await repo.addUser(
        email: 'taken@example.com',
        password: 'password2',
        name: 'First',
        role: Role.user,
      );
      expect(
        () => repo.addUser(
          email: 'taken@example.com',
          password: 'password3',
          name: 'Second',
          role: Role.user,
        ),
        throwsA(isA<EmailAlreadyInUseException>()),
      );
    });
  });
}
