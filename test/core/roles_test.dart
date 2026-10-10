import 'package:flutter_app/src/core/roles.dart';
import 'package:flutter_app/src/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

/// The permission matrix, written out once so a change to it has to be
/// deliberate.
///
/// This file is the matrix the owner signed off, not a restatement of the
/// getters: if someone widens a capability to make a screen work, a test
/// fails and the conversation happens before the payroll is on a supervisor's
/// phone.
void main() {
  group('admin does everything', () {
    test('every capability is granted', () {
      const r = Role.admin;
      expect(r.canViewAttendance, isTrue);
      expect(r.canMarkAttendance, isTrue);
      expect(r.canViewWages, isTrue);
      expect(r.canViewPayroll, isTrue);
      expect(r.canManageWorkers, isTrue);
      expect(r.canViewLedger, isTrue);
      expect(r.canRecordLedgerEntries, isTrue);
      expect(r.canCreateBills, isTrue);
      expect(r.canVoidLedgerEntries, isTrue);
      expect(r.canManagePayrollPolicy, isTrue);
      expect(r.canManageUsers, isTrue);
    });
  });

  group('normal user reads attendance and the ledger, posts billing, and '
      'nothing else', () {
    const r = Role.user;

    test('may read', () {
      expect(r.canViewAttendance, isTrue);
      expect(r.canViewLedger, isTrue);
    });

    test('may not write attendance, or see any money rate or total', () {
      expect(r.canMarkAttendance, isFalse);
      expect(r.canViewWages, isFalse);
      expect(r.canViewPayroll, isFalse);
    });

    test('may not manage workers, the worker ledger, policy or users', () {
      expect(r.canManageWorkers, isFalse);
      expect(r.canRecordLedgerEntries, isFalse);
      expect(r.canManagePayrollPolicy, isFalse);
      expect(r.canManageUsers, isFalse);
    });

    test('may create and post bills and payments on a customer or supplier '
        'account, now that billing is confirmed', () {
      expect(r.canCreateBills, isTrue);
    });

    test('may never void a posted bill or payment, even one they posted '
        'themselves', () {
      expect(r.canVoidLedgerEntries, isFalse);
    });
  });

  group('fromCode fails closed', () {
    test('known codes round-trip', () {
      for (final role in Role.values) {
        expect(Role.fromCode(role.code), role);
      }
    });

    test('unknown, empty and missing codes resolve to the weakest role', () {
      expect(Role.fromCode('owner'), Role.user);
      expect(Role.fromCode('ADMIN'), Role.user);
      expect(Role.fromCode(''), Role.user);
      expect(Role.fromCode(null), Role.user);
    });

    test('a user document with no role is not an admin', () {
      final parsed = AppUser.fromMap('u1', const {
        'bizId': 'biz-1',
        'email': 'u1@example.com',
        'name': 'U1',
      });
      expect(parsed.role, Role.user);
      expect(parsed.isAdmin, isFalse);
    });
  });

  test('AppUser.copyWith keeps identity and business fixed', () {
    final user = AppUser(
      id: 'u1',
      bizId: 'biz-1',
      email: 'u1@example.com',
      name: 'U1',
      role: Role.user,
      createdAt: DateTime(2026, 1, 1),
    );
    final promoted = user.copyWith(name: 'Updated', role: Role.admin);

    expect(promoted.id, 'u1');
    expect(promoted.bizId, 'biz-1');
    expect(promoted.email, 'u1@example.com');
    expect(promoted.createdAt, DateTime(2026, 1, 1));
    expect(promoted.name, 'Updated');
    expect(promoted.role, Role.admin);
  });

  test('toMap stores the stable code, not the label', () {
    final map = AppUser(
      id: 'u1',
      bizId: 'biz-1',
      email: 'u1@example.com',
      name: 'U1',
      role: Role.admin,
    ).toMap();

    expect(map['role'], 'admin');
    expect(map.containsKey('id'), isFalse, reason: 'id is the document id');
    expect(AppUser.fromMap('u1', map).role, Role.admin);
  });
}
