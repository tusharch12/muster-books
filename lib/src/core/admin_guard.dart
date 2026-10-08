/// The last-admin rule: **a business may never be left with zero admins.**
///
/// Nothing else in the app can repair that state. Admin is the only capability
/// that can create or promote a user ([Role.canManageUsers]), and there is no
/// public sign-up after the first account, so a business with no admin has no
/// door left - its attendance and ledger are readable forever and writable
/// never, and the only fix is somebody with database access.
///
/// So it is checked here, as arithmetic over a list, with no Firestore and no
/// `async` anywhere in sight. It is a business rule, and the data layer that
/// enforces it inside a transaction should be doing nothing more than calling
/// [checkKeepsAnAdmin] on the users it just read.
library;

import '../models/app_user.dart';
import 'roles.dart';

/// A single proposed change to a business's user list.
///
/// Only the two shapes that can *reduce* the admin count are modelled, since
/// those are the only ones the rule cares about. Adding a user never needs the
/// guard.
class ProposedUserChange {
  /// Change [uid]'s role to [newRole]. A promotion is as valid an input as a
  /// demotion - it simply always passes.
  const ProposedUserChange.roleChange(this.uid, Role this.newRole);

  /// Remove [uid] from the business.
  const ProposedUserChange.removal(this.uid) : newRole = null;

  final String uid;

  /// The role [uid] would end up with, or null when they would be removed.
  final Role? newRole;

  bool get isRemoval => newRole == null;
}

/// Thrown when a user-management operation would leave the business with no
/// admin.
///
/// Part of the repository contract, not an implementation detail: every
/// mutating method on `UserRepository` documents this, and the add-user screen
/// is expected to show [message] as-is.
class LastAdminException implements Exception {
  const LastAdminException([
    this.message =
        'This business would be left without an admin. '
            'Make someone else an admin first.',
  ]);

  final String message;

  @override
  String toString() => 'LastAdminException: $message';
}

/// How many admins [users] would contain after [change] is applied.
///
/// [users] must be the current user list of **one** business, read as close to
/// the write as possible. The guard counts only what it is handed: a [change]
/// naming a uid that is not in [users] is treated as a no-op, because a stale
/// or filtered list must never be the evidence that a change was safe. Proving
/// the uid exists is the data layer's job, inside the same transaction.
int adminCountAfter(Iterable<AppUser> users, ProposedUserChange change) {
  var count = 0;
  for (final user in users) {
    if (user.id == change.uid) {
      if (change.isRemoval) continue;
      if (change.newRole == Role.admin) count++;
      continue;
    }
    if (user.isAdmin) count++;
  }
  return count;
}

/// Whether [change] would leave the business with no admin at all.
///
/// The test is on the *result*, not on the size of the drop: a change is
/// refused when zero admins remain, full stop. A degenerate business that
/// already has no admin therefore cannot be edited further - except by a
/// promotion, which raises the count above zero and is allowed. That is the
/// one repair, and it stays open on purpose.
///
/// Self-demotion and self-removal are not special-cased. An admin stepping
/// down while another admin exists is a legitimate thing to do; the only case
/// that could lock the business out is the one this rule already catches.
bool wouldLeaveNoAdmin(Iterable<AppUser> users, ProposedUserChange change) =>
    adminCountAfter(users, change) == 0;

/// Throws [LastAdminException] when [change] would leave no admin.
///
/// The form the data layer calls: one line before the write, so refusing is
/// not something a caller can forget to check the return value of.
void checkKeepsAnAdmin(Iterable<AppUser> users, ProposedUserChange change) {
  if (wouldLeaveNoAdmin(users, change)) throw const LastAdminException();
}
