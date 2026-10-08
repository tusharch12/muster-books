import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/auth_exceptions.dart';
import '../../providers/repository_providers.dart';
import '../common/state_views.dart';

/// Which half of the one-screen flow is showing.
enum _FormMode {
  /// The normal state: email + password, nothing else. No sign-up link is
  /// shown here on purpose - see the class comment below.
  signIn,

  /// Revealed automatically when a sign-in attempt reports that no account
  /// exists for the typed email at all.
  firstRun,
}

/// Login, and the only sign-up this app has.
///
/// There is deliberately no persistent "create an account" link. Every later
/// account is created by an admin through the users screen, never by a
/// stranger finding this form - so a visible sign-up invitation here would be
/// advertising a door that, for everyone but the very first person, does not
/// exist.
///
/// What *does* exist is the first door: the one business-creating sign-up in
/// [SessionRepository.signUpFirstAdmin]. This screen detects the need for it
/// the same way a person would discover it by using the app - by trying to
/// sign in and being told nobody by that email exists yet - rather than by
/// checking some separate "has anyone ever signed up on this device" flag.
/// Concretely: submitting the form always attempts [SessionRepository.signIn]
/// first; an [AccountNotFoundException] reveals the name field and switches
/// the same button to "Create account" rather than opening a different
/// screen. A wrong password never reaches that branch, so it can never be
/// mistaken for an invitation to start a new business - only "no account at
/// all for this email" does.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _businessName = TextEditingController();

  _FormMode _mode = _FormMode.signIn;
  bool _submitting = false;
  String? _error;
  bool _offline = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _businessName.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
      _offline = false;
    });

    final repo = ref.read(sessionRepositoryProvider);
    try {
      if (_mode == _FormMode.signIn) {
        await repo.signIn(email: _email.text, password: _password.text);
        // AuthGate watches sessionProvider and swaps to AppShell on its own;
        // there is nothing further to navigate to from here.
      } else {
        await repo.signUpFirstAdmin(
          email: _email.text,
          password: _password.text,
          name: _name.text,
          businessName: _businessName.text,
        );
      }
    } on AccountNotFoundException {
      setState(() => _mode = _FormMode.firstRun);
    } on InvalidCredentialsException catch (e) {
      setState(() => _error = e.message);
    } on NoMembershipException catch (e) {
      setState(() => _error = e.message);
    } on EmailAlreadyInUseException catch (e) {
      setState(() {
        _mode = _FormMode.signIn;
        _error = '${e.message} Try logging in instead.';
      });
    } on OfflineAuthException {
      setState(() => _offline = true);
    } catch (e) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _backToSignIn() {
    setState(() {
      _mode = _FormMode.signIn;
      _error = null;
      _offline = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isFirstRun = _mode == _FormMode.firstRun;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.how_to_reg_rounded,
                      size: 48,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Muster Books',
                      textAlign: TextAlign.center,
                      style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isFirstRun
                          ? "We don't have an account for this email yet - "
                              'tell us your name and we will set up a new '
                              'business for you.'
                          : 'Attendance, billing and the ledger, in one app.',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_offline) ...[
                      const NoticeBanner(
                        tone: NoticeTone.warning,
                        icon: Icons.wifi_off_rounded,
                        message:
                            "You're offline. Check your connection and try again.",
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_error != null) ...[
                      NoticeBanner(
                        tone: NoticeTone.danger,
                        icon: Icons.error_outline,
                        message: _error!,
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextFormField(
                      controller: _email,
                      enabled: !_submitting,
                      autofillHints: const [AutofillHints.email],
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.mail_outline),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter your email'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      enabled: !_submitting,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      textInputAction:
                          isFirstRun ? TextInputAction.next : TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                      onFieldSubmitted: isFirstRun ? null : (_) => _submit(),
                      validator: (v) => (v == null || v.length < 6)
                          ? 'At least 6 characters'
                          : null,
                    ),
                    if (isFirstRun) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _name,
                        enabled: !_submitting,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Your name',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Enter your name'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _businessName,
                        enabled: !_submitting,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: 'Business name (optional)',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        onFieldSubmitted: (_) => _submit(),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.4),
                            )
                          : Text(isFirstRun ? 'Create account' : 'Log in'),
                    ),
                    if (isFirstRun) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _submitting ? null : _backToSignIn,
                        child: const Text('I already have an account'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
