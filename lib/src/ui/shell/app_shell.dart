import 'package:flutter/material.dart';

import '../ledger/ledger_accounts_screen.dart';
import '../muster/muster_screen.dart';
import '../settings/settings_screen.dart';
import '../today/today_screen.dart';
import '../workers/workers_screen.dart';

/// Bottom navigation over the five places the owner goes.
///
/// An [IndexedStack] keeps each tab alive, so flicking from Today to Register
/// and back does not throw away the scroll position or re-run the day's
/// stream subscription.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  static const _destinations = <NavigationDestination>[
    NavigationDestination(
      icon: Icon(Icons.how_to_reg_outlined),
      selectedIcon: Icon(Icons.how_to_reg),
      label: 'Today',
    ),
    NavigationDestination(
      icon: Icon(Icons.groups_outlined),
      selectedIcon: Icon(Icons.groups),
      label: 'Workers',
    ),
    NavigationDestination(
      icon: Icon(Icons.grid_on_outlined),
      selectedIcon: Icon(Icons.grid_on),
      label: 'Register',
    ),
    NavigationDestination(
      icon: Icon(Icons.account_balance_wallet_outlined),
      selectedIcon: Icon(Icons.account_balance_wallet),
      label: 'Ledger',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings),
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          TodayScreen(),
          WorkersScreen(),
          MusterScreen(),
          LedgerAccountsScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: _destinations,
      ),
    );
  }
}
