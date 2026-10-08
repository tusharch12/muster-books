import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/repository_providers.dart';
import '../ledger/ledger_accounts_screen.dart';
import '../muster/muster_screen.dart';
import '../settings/settings_screen.dart';
import '../today/bills_placeholder_screen.dart';
import '../today/today_screen.dart';
import '../workers/workers_screen.dart';

/// Bottom navigation, shaped by what the signed-in role may do.
///
/// Workers and Settings are **removed** for a normal user, not greyed out -
/// there is nothing in either screen a normal user may act on (no worker
/// management, no payroll policy, and user management is admin-only), so
/// showing a disabled tab would be a dead end with no explanation. A fourth
/// tab, a Bills placeholder, takes their place: billing is not built yet, but
/// it is the one feature a normal user will eventually act on
/// (`Role.canCreateBills`), so the tab names that destination rather than
/// just disappearing to three.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(roleProvider);
    final showWorkers = role.canManageWorkers;
    final showSettings = role.canManagePayrollPolicy || role.canManageUsers;

    final pages = <Widget>[
      const TodayScreen(),
      if (showWorkers) const WorkersScreen(),
      const MusterScreen(),
      const LedgerAccountsScreen(),
      if (showSettings) const SettingsScreen() else const BillsPlaceholderScreen(),
    ];

    final destinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.how_to_reg_outlined),
        selectedIcon: Icon(Icons.how_to_reg),
        label: 'Today',
      ),
      if (showWorkers)
        const NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          selectedIcon: Icon(Icons.groups),
          label: 'Workers',
        ),
      const NavigationDestination(
        icon: Icon(Icons.grid_on_outlined),
        selectedIcon: Icon(Icons.grid_on),
        label: 'Register',
      ),
      const NavigationDestination(
        icon: Icon(Icons.account_balance_wallet_outlined),
        selectedIcon: Icon(Icons.account_balance_wallet),
        label: 'Ledger',
      ),
      if (showSettings)
        const NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Settings',
        )
      else
        const NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: 'Bills',
        ),
    ];

    // Defensive only: a role change mid-session (an admin demotes themselves
    // on another device) must not leave the selected index pointing past the
    // end of a now-shorter tab list.
    final index = _index >= pages.length ? 0 : _index;

    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: destinations,
      ),
    );
  }
}
