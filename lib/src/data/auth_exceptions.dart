/// Shared sign-in exception vocabulary for both data-layer implementations.
///
/// `SessionRepository` (in `lib/src/repositories/repositories.dart`, owned by
/// the tech lead) only promises a `Future<Session>` or an exception - it does
/// not define exception *types*, because the interface is backend-agnostic by
/// design. The login screen still needs to tell "nobody has ever signed up
/// with this email" apart from "wrong password" apart from "no signal at all",
/// so it can decide whether to reveal the first-run "create your business"
/// fields, show a plain credentials error, or say the device is offline.
///
/// These four exceptions are that shared vocabulary. [FakeUserDirectory] and
/// [FirebaseSessionRepository] both throw them for the matching situation, so
/// the UI reacts the same way regardless of which backend is wired in -
/// exactly the same spirit as `LastAdminException` in `core/admin_guard.dart`,
/// just declared in the data layer instead of the core layer because it is
/// about the *transport* (an auth attempt), not the business rule.
library;

/// No account exists for this email at all, on either backend. The signal
/// the login screen uses to switch itself into "create your business" mode
/// instead of showing a generic error.
class AccountNotFoundException implements Exception {
  const AccountNotFoundException([
    this.message = 'No account found for this email.',
  ]);

  final String message;

  @override
  String toString() => 'AccountNotFoundException: $message';
}

/// An account exists, but the password did not match it (or the credential
/// was otherwise rejected). Deliberately worded the same as "no account" on
/// screen - see the login screen's class comment for why - but kept as a
/// distinct type so the two can still be told apart in code.
class InvalidCredentialsException implements Exception {
  const InvalidCredentialsException([
    this.message = 'Incorrect email or password.',
  ]);

  final String message;

  @override
  String toString() => 'InvalidCredentialsException: $message';
}

/// The credential is valid, but there is no user document for this uid in any
/// business - a removed member whose auth account was never deleted (a
/// client cannot delete another person's credential; see `AppUser`'s class
/// comment). Signing in resolves this uid to *signed out*, never to a guest
/// with reduced rights, so this is thrown rather than a session being
/// invented.
class NoMembershipException implements Exception {
  const NoMembershipException([
    this.message = 'This account is not part of a business anymore. '
        'Ask an admin to add you again.',
  ]);

  final String message;

  @override
  String toString() => 'NoMembershipException: $message';
}

/// The attempt could not reach the server at all. Stated as a plain fact, not
/// an error the person did something wrong to cause - marking attendance
/// offline is normal for this app; signing in for the first time is the one
/// thing that genuinely needs a connection.
class OfflineAuthException implements Exception {
  const OfflineAuthException([
    this.message = "You're offline. Check your connection and try again.",
  ]);

  final String message;

  @override
  String toString() => 'OfflineAuthException: $message';
}

/// [SessionRepository.signUpFirstAdmin] or [UserRepository.addUser] was asked
/// to create an account for an email that already has one.
class EmailAlreadyInUseException implements Exception {
  const EmailAlreadyInUseException([
    this.message = 'An account with this email already exists.',
  ]);

  final String message;

  @override
  String toString() => 'EmailAlreadyInUseException: $message';
}
