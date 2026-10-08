import '../core/roles.dart';
import 'converters.dart';

/// Someone who can sign in, and the business they belong to.
///
/// ## Why this model carries [bizId] when `Worker` does not
///
/// A worker is only ever read from inside a business, so the business is
/// already known by the time the document is fetched and does not need to be
/// repeated on it. A user is the opposite: at sign-in all that exists is a
/// Firebase Auth uid, and the business has to be *found* from it. So the user
/// document is the uid-keyed record that answers "which business, and as
/// what", and both answers have to live on it.
///
/// That is also the end of `bizId == uid`. It held while the app was
/// owner-only - one person, one business, no lookup. A business with several
/// users cannot derive its id from whichever of them happens to be signed in,
/// so the data layer reads it from here instead. The owner's own uid keeps
/// working as the `bizId` of the business they created; it simply stops being
/// a rule and becomes a stored value.
///
/// ## Membership is the permission
///
/// Removing a user deletes this document. A client cannot delete another
/// person's auth credential, so that credential may well outlive the
/// membership - which means the absence of this document must be what denies
/// access, in the security rules and in the session stream alike. A signed-in
/// uid with no user document is not a visitor with reduced rights; it is
/// signed out.
class AppUser {
  const AppUser({
    required this.id,
    required this.bizId,
    required this.email,
    required this.name,
    required this.role,
    this.createdAt,
    this.updatedAt,
  });

  /// The Firebase Auth uid. Also the document id, which is what lets the
  /// security rules check membership with `request.auth.uid` and no query.
  final String id;

  /// The business this user may read and write. Never changes; moving someone
  /// between businesses means removing and re-adding them.
  final String bizId;

  /// The sign-in identity. Stored as well as held in Auth so the user list
  /// can be rendered without an admin-privileged lookup, and so `actor`
  /// stamps can fall back to something a human recognises.
  final String email;

  /// Display name, used on screen and for the `markedBy` / `editedBy` stamp.
  final String name;

  /// What this user may do. See [Role] for the matrix.
  final Role role;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Convenience for the last-admin guard and for counting admins. Screens
  /// should ask a capability (`role.canViewWages`) rather than this.
  bool get isAdmin => role == Role.admin;

  /// Only [name] and [role] are editable, and that is deliberate.
  ///
  /// [email] is an Auth credential, not a field - rewriting it here would
  /// leave the document disagreeing with what the person actually signs in
  /// with. [id] and [bizId] are identity. A general-purpose setter over all
  /// of them would make "rename a user" capable of silently reassigning a
  /// role or a business.
  AppUser copyWith({
    String? name,
    Role? role,
    DateTime? updatedAt,
  }) =>
      AppUser(
        id: id,
        bizId: bizId,
        email: email,
        name: name ?? this.name,
        role: role ?? this.role,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'bizId': bizId,
        'email': email,
        'name': name,
        'role': role.code,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory AppUser.fromMap(String id, Map<String, Object?> map) => AppUser(
        id: id,
        bizId: map['bizId'] as String? ?? '',
        email: map['email'] as String? ?? '',
        name: map['name'] as String? ?? '',
        // Fails closed on a missing or unknown code - see [Role.fromCode].
        role: Role.fromCode(map['role'] as String?),
        createdAt: asDateOrNull(map['createdAt']),
        updatedAt: asDateOrNull(map['updatedAt']),
      );
}
