import 'package:flutter_app/src/core/admin_guard.dart';
import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

/// The last-admin rule: **a business may never be left with zero admins.**
///
/// There is no recovery path from that state inside the app - only an admin
/// can promote anyone, and there is no sign-up after the first account - so
/// these cases are the ones standing between a mistaken tap and a business
/// locked out of its own ledger.
void main() {
  AppUser userOf(String id, Role role) => AppUser(
        id: id,
        bizId: 'biz-1',
        email: '$id@example.com',
        name: id,
        role: role,
      );

  final soleAdmin = userOf('a1', Role.admin);
  final secondAdmin = userOf('a2', Role.admin);
  final normal = userOf('u1', Role.user);

  group('removal', () {
    test('removing the only admin is refused', () {
      final users = [soleAdmin, normal];
      expect(
        wouldLeaveNoAdmin(users, const ProposedUserChange.removal('a1')),
        isTrue,
      );
      expect(
        () => checkKeepsAnAdmin(users, const ProposedUserChange.removal('a1')),
        throwsA(isA<LastAdminException>()),
      );
    });

    test('removing one of two admins is allowed', () {
      final users = [soleAdmin, secondAdmin, normal];
      expect(
        wouldLeaveNoAdmin(users, const ProposedUserChange.removal('a1')),
        isFalse,
      );
      expect(adminCountAfter(users, const ProposedUserChange.removal('a1')), 1);
    });

    test('removing a normal user never trips the rule', () {
      expect(
        wouldLeaveNoAdmin(
          [soleAdmin, normal],
          const ProposedUserChange.removal('u1'),
        ),
        isFalse,
      );
    });
  });

  group('role change', () {
    test('demoting the only admin is refused', () {
      final users = [soleAdmin, normal];
      expect(
        wouldLeaveNoAdmin(
          users,
          const ProposedUserChange.roleChange('a1', Role.user),
        ),
        isTrue,
      );
      expect(
        () => checkKeepsAnAdmin(
          users,
          const ProposedUserChange.roleChange('a1', Role.user),
        ),
        throwsA(isA<LastAdminException>()),
      );
    });

    test('demoting one of two admins is allowed', () {
      expect(
        wouldLeaveNoAdmin(
          [soleAdmin, secondAdmin],
          const ProposedUserChange.roleChange('a1', Role.user),
        ),
        isFalse,
      );
    });

    test('promoting a normal user is always allowed', () {
      expect(
        wouldLeaveNoAdmin(
          [soleAdmin, normal],
          const ProposedUserChange.roleChange('u1', Role.admin),
        ),
        isFalse,
      );
    });

    test('re-asserting the only admin as admin is a no-op, not a demotion',
        () {
      expect(
        adminCountAfter(
          [soleAdmin, normal],
          const ProposedUserChange.roleChange('a1', Role.admin),
        ),
        1,
      );
    });
  });

  group('degenerate lists', () {
    test('a business with no admin can still be repaired by a promotion', () {
      expect(
        wouldLeaveNoAdmin(
          [normal],
          const ProposedUserChange.roleChange('u1', Role.admin),
        ),
        isFalse,
      );
    });

    test('a business with no admin refuses anything that keeps it that way',
        () {
      expect(
        wouldLeaveNoAdmin([normal], const ProposedUserChange.removal('u1')),
        isTrue,
      );
    });

    test('an empty list has no admin to lose, and so refuses', () {
      expect(
        wouldLeaveNoAdmin(const [], const ProposedUserChange.removal('a1')),
        isTrue,
      );
    });

    test('a uid absent from the list is a no-op, and cannot excuse a change',
        () {
      // The stale-list case. 'ghost' is not in the business, so the admin
      // count is unchanged - which here means the sole admin still counts and
      // nothing is refused. The guard counts only what it is handed.
      expect(
        adminCountAfter(
          [soleAdmin, normal],
          const ProposedUserChange.removal('ghost'),
        ),
        1,
      );
    });
  });

  test('self-demotion is allowed while another admin exists', () {
    expect(
      wouldLeaveNoAdmin(
        [soleAdmin, secondAdmin],
        const ProposedUserChange.roleChange('a2', Role.user),
      ),
      isFalse,
    );
  });
}
