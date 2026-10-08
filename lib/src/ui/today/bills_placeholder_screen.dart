import 'package:flutter/material.dart';

import '../common/state_views.dart';

/// Stands in for the Bills tab until billing ships.
///
/// Shown to a normal user in place of Workers/Settings - see `AppShell`'s
/// class comment - because `Role.canCreateBills` is reserved for exactly this
/// role once the feature lands, so naming the destination now is honest about
/// what is coming rather than silent about what is missing.
class BillsPlaceholderScreen extends StatelessWidget {
  const BillsPlaceholderScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bills')),
      body: const EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'Billing is not built yet',
        message: 'Raising and tracking bills will appear here once this '
            'feature ships. For now, attendance and the ledger are ready to '
            'use from the tabs below.',
      ),
    );
  }
}
