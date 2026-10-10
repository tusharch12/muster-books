import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/repository_providers.dart';
import '../ledger/ledger_accounts_screen.dart';
import '../ledger/quick_bill_screen.dart';
import '../muster/muster_screen.dart';
import '../settings/settings_screen.dart';
import '../today/today_screen.dart';
import '../workers/workers_screen.dart';

/// Bottom navigation, shaped by what the signed-in role may do.
///
/// Workers and Settings are **removed** for a normal user, not greyed out -
/// there is nothing in either screen a normal user may act on (no worker
/// management, no payroll policy, and user management is admin-only), so
/// showing a disabled tab would be a dead end with no explanation.
///
/// ### The fifth tab, and the nav decision behind it
///
/// Billing landed with `Role.canCreateBills` now `true` for [Role.user], so
/// the slot that used to hold a "Billing is not built yet" placeholder now
/// holds [QuickBillScreen] - a one-tap "New bill" shortcut, **not** a second
/// copy of the receivables dashboard. The reasoning:
///
///  * A normal user already reaches the full dashboard - every customer and
///    supplier, every bill, the Billed/Received/Due strip, the Bills/
///    Payments/Ledger tabs - one tap away on the **Ledger** tab
///    ([LedgerAccountsScreen]'s customer segment, unconditionally visible to
///    both roles). Putting the same dashboard behind a second tab would be
///    one screen under two names, not two destinations.
///  * The owner's reference screenshots and the Create Bill design both
///    emphasised fast, repeated bill creation - someone billing several
///    customers back-to-back wants the next blank bill in one tap, not a
///    party list to re-navigate every time. [QuickBillScreen] is exactly
///    that one tap, with just enough of a trail (recently billed customers)
///    to resume a bill mid-sequence.
///
/// **Admin gets no equivalent fast-path tab.** Admin's bar is already at
/// five destinations (Today/Workers/Register/Ledger/Settings) with no spare
/// slot, and admin is, day to day, more often reviewing and voiding than
/// posting a long run of bills in one sitting - the Ledger tab's existing
/// path (Ledger -> Customers -> party -> Bills tab -> "New bill") is judged
/// good enough for that lower-frequency case. If that judgment turns out
/// wrong once real billing volume shows up, the fix is additive: give admin
/// a sixth destination, or swap Settings and this shortcut's positions -
/// nothing here forecloses it.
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
      if (showSettings) const SettingsScreen() else const QuickBillScreen(),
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
