import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/ledger.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'ledger_screen.dart';

/// Account list, one tab per [LedgerPartyType].
///
/// The supplier tab is the same code as the worker tab with a different enum
/// value - which is the whole point of building the ledger generically.
class LedgerAccountsScreen extends ConsumerStatefulWidget {
  const LedgerAccountsScreen({super.key});

  @override
  ConsumerState<LedgerAccountsScreen> createState() =>
      _LedgerAccountsScreenState();
}

class _LedgerAccountsScreenState extends ConsumerState<LedgerAccountsScreen> {
  LedgerPartyType _type = LedgerPartyType.worker;

  @override
  Widget build(BuildContext context) {
    final vocab = ref.watch(ledgerVocabularyProvider(_type));
    final partiesAsync = ref.watch(ledgerPartiesProvider(_type));
    final symbol = ref.watch(currencySymbolProvider);
    final canRecord = ref.watch(roleProvider).canRecordLedgerEntries;

    return Scaffold(
      appBar: AppBar(title: const Text('Ledger')),
      floatingActionButton: _type == LedgerPartyType.supplier && canRecord
          ? FloatingActionButton.extended(
              heroTag: 'fab-add-supplier',
              onPressed: _addSupplier,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('Add supplier'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: SegmentedButton<LedgerPartyType>(
              segments: const [
                ButtonSegment(
                  value: LedgerPartyType.worker,
                  icon: Icon(Icons.groups_outlined),
                  label: Text('Workers'),
                ),
                ButtonSegment(
                  value: LedgerPartyType.supplier,
                  icon: Icon(Icons.local_shipping_outlined),
                  label: Text('Suppliers'),
                ),
              ],
              selected: {_type},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          Expanded(
            child: switch (partiesAsync) {
              AsyncError(:final error) => ErrorState(
                  message: 'Could not load accounts.\n$error',
                  onRetry: () => ref.invalidate(ledgerPartiesProvider(_type)),
                ),
              AsyncLoading() when !partiesAsync.hasValue => const LoadingState(),
              AsyncValue(:final value) when (value ?? const []).isEmpty =>
                EmptyState(
                  icon: Icons.account_balance_wallet_outlined,
                  title: vocab.emptyTitle,
                  message: vocab.emptyMessage,
                ),
              AsyncValue(:final value) => ListView.builder(
                  itemCount: value!.length,
                  padding: const EdgeInsets.only(bottom: 96),
                  itemBuilder: (context, i) => _PartyTile(
                    key: ValueKey(value[i].id),
                    party: value[i],
                    vocab: vocab,
                    symbol: symbol,
                  ),
                ),
            },
          ),
        ],
      ),
    );
  }

  Future<void> _addSupplier() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add supplier'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Supplier name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    await ref.read(ledgerControllerProvider).addSupplier(name);
  }
}

class _PartyTile extends StatelessWidget {
  const _PartyTile({
    required this.party,
    required this.vocab,
    required this.symbol,
    super.key,
  });

  final LedgerParty party;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final settled = party.balance.abs() < 0.5;

    return ListTile(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LedgerScreen(
            partyId: party.id,
            partyType: party.partyType,
          ),
        ),
      ),
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: Icon(
          vocab.isWorker
              ? Icons.person_outline
              : Icons.storefront_outlined,
        ),
      ),
      title: Text(
        party.name,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        settled ? 'Nothing outstanding' : vocab.balanceLabel(party.balance),
      ),
      trailing: Text(
        Fmt.money(party.balance.abs(), symbol),
        style: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: settled
              ? scheme.onSurfaceVariant
              : (party.balance > 0 ? scheme.error : scheme.primary),
          fontFamily: 'IBM Plex Mono',
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
