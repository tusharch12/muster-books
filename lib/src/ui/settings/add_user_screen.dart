import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/roles.dart';
import '../../data/auth_exceptions.dart';
import '../../providers/user_providers.dart';
import '../common/state_views.dart';

/// Adds a person to this business, with a role chosen up front.
///
/// The "this person will be able to..." list below the role picker is built
/// by calling the exact same ten [Role] capability getters every other
/// screen gates on (see [_capabilityRows]) - never a second, hand-written
/// copy of the permission matrix. That is deliberate: a hardcoded preview
/// list would describe what the matrix meant on the day someone wrote it,
/// and would say nothing true the day it changed. Reading the getters live
/// means the preview and the real gating can never say different things.
class AddUserScreen extends ConsumerStatefulWidget {
  const AddUserScreen({super.key});

  @override
  ConsumerState<AddUserScreen> createState() => _AddUserScreenState();
}

class _AddUserScreenState extends ConsumerState<AddUserScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  Role _role = Role.user;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(userControllerProvider).addUser(
            email: _email.text,
            password: _password.text,
            name: _name.text,
            role: _role,
          );
      if (mounted) Navigator.of(context).pop();
    } on EmailAlreadyInUseException catch (e) {
      setState(() => _error = e.message);
    } on OfflineAuthException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Could not add this user. $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// The whole permission matrix, as (label, granted) pairs read straight off
  /// [role]'s getters. See the class comment for why this exists instead of
  /// a second written-out list.
  List<(String, bool)> _capabilityRows(Role role) => [
        ('View attendance and the register', role.canViewAttendance),
        ('Mark attendance', role.canMarkAttendance),
        ("See workers' wages and rates", role.canViewWages),
        ('See payroll totals and payouts', role.canViewPayroll),
        ('Add, edit and exit workers', role.canManageWorkers),
        ('View the ledger and balances', role.canViewLedger),
        ('Record advances, fines and payments', role.canRecordLedgerEntries),
        ('Raise bills', role.canCreateBills),
        ('Change payroll policy', role.canManagePayrollPolicy),
        ('Add, change or remove users', role.canManageUsers),
      ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Add user')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
          children: [
            if (_error != null) ...[
              NoticeBanner(
                tone: NoticeTone.danger,
                icon: Icons.error_outline,
                message: _error!,
              ),
              const SizedBox(height: 14),
            ],
            TextFormField(
              controller: _name,
              enabled: !_submitting,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter their name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              enabled: !_submitting,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter their email' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              enabled: !_submitting,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Temporary password',
                helperText: 'Share this with them directly. They can sign in '
                    'with it right away.',
              ),
              validator: (v) =>
                  (v == null || v.length < 6) ? 'At least 6 characters' : null,
            ),
            const SizedBox(height: 20),
            Text('Role', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<Role>(
              segments: [
                for (final role in Role.values)
                  ButtonSegment(value: role, label: Text(role.label)),
              ],
              selected: {_role},
              showSelectedIcon: false,
              onSelectionChanged: _submitting
                  ? null
                  : (s) => setState(() => _role = s.first),
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: '${_role.label} will be able to...',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (label, granted) in _capabilityRows(_role))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            granted ? Icons.check_circle : Icons.cancel_outlined,
                            size: 18,
                            color: granted ? scheme.primary : scheme.outline,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              label,
                              style: TextStyle(
                                color: granted ? null : scheme.onSurfaceVariant,
                                decoration: granted
                                    ? null
                                    : TextDecoration.lineThrough,
                                decorationColor: scheme.outline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Text('Add user'),
            ),
          ],
        ),
      ),
    );
  }
}
