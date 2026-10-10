import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import 'create_bill_screen.dart';

/// The fast path into billing - the bottom-nav "Bills" destination a normal
/// user gets in the slot an admin uses for Settings. See `app_shell.dart`'s
/// class doc comment for the full nav decision this answers.
///
/// A normal user already has the full receivables/payables dashboard one tap
/// away, on the Ledger tab (`LedgerAccountsScreen`'s customer segment) -
/// every party, every bill, every tab, the Billed/Received/Due strip, all of
/// it. Duplicating that dashboard here would be the same screen twice under
/// two names. What that dashboard does *not* offer in a single tap is what
/// someone billing several customers back-to-back actually wants: skip the
/// party list, post the next bill. This screen is that shortcut and nothing
/// more - one prominent action, plus just enough of a trail (recently
/// billed customers) to resume mid-sequence without a detour through the
/// Ledger tab.
class QuickBillScreen extends ConsumerWidget {
  const QuickBillScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final symbol = ref.watch(currencySymbolProvider);
    final vocab = ref.watch(ledgerVocabularyProvider(LedgerPartyType.customer));
    final partiesAsync =
        ref.watch(ledgerPartiesProvider(LedgerPartyType.customer));
    final recent = [...(partiesAsync.valueOrNull ?? const [])]..sort(
        (a, b) => (b.updatedAt ?? DateTime(0))
            .compareTo(a.updatedAt ?? DateTime(0)),
      );

    return Scaffold(
      appBar: AppBar(title: const Text('Bills')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
        children: [
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    const CreateBillScreen(partyType: LedgerPartyType.customer),
              ),
            ),
            icon: const Icon(Icons.post_add_outlined),
            label: const Text('New bill'),
          ),
          const SizedBox(height: 8),
          Text(
            'Pick or add a customer on the next screen, then bill them '
            'straight away.',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 28),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'No customers yet - "New bill" above adds one and bills them '
                'in the same flow.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            )
          else ...[
            Text(
              'Recent customers',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final party in recent.take(8))
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(party.name),
                  subtitle: Text(vocab.balanceLabel(party.balance)),
                  trailing: Text(Fmt.money(party.balance.abs(), symbol)),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CreateBillScreen(
                        partyId: party.id,
                        partyType: LedgerPartyType.customer,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
