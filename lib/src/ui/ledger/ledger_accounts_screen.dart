import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/ledger.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import 'ledger_screen.dart';
import 'party_detail_screen.dart';

/// Account list, one segment per [LedgerPartyType] - worker, supplier, and
/// now customer.
///
/// The supplier and customer segments are the same code with a different
/// enum value, which is the whole point of building the ledger generically
/// - and both get the receivable/payable hero banner from the approved
/// dashboard design; workers do not, because there is no single "total"
/// figure an owner checks across every worker's advance account the way
/// they check one supplier's or one customer's (see
/// [LedgerVocabulary.totalLabel]'s doc comment).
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
    final isWorker = _type == LedgerPartyType.worker;
    // Adding a new supplier or customer party is a prerequisite of billing
    // them, not a worker-ledger write, so it rides on `canCreateBills` - the
    // same capability that lets a normal user post a bill or payment on that
    // account once it exists - rather than `canRecordLedgerEntries`, whose
    // scope is now the worker ledger only (see that getter's doc comment in
    // `core/roles.dart`).
    final canAddParty = !isWorker && ref.watch(roleProvider).canCreateBills;

    return Scaffold(
      appBar: AppBar(title: const Text('Ledger')),
      floatingActionButton: canAddParty
          ? FloatingActionButton.extended(
              heroTag: 'fab-add-party',
              onPressed: _addParty,
              icon: Icon(
                _type == LedgerPartyType.supplier
                    ? Icons.add_business_outlined
                    : Icons.person_add_alt_outlined,
              ),
              label: Text('Add ${vocab.partyNoun}'),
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
                ButtonSegment(
                  value: LedgerPartyType.customer,
                  icon: Icon(Icons.storefront_outlined),
                  label: Text('Customers'),
                ),
              ],
              selected: {_type},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          if (!isWorker)
            _TotalBanner(type: _type, vocab: vocab, symbol: symbol),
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

  Future<void> _addParty() async {
    final vocab = ref.read(ledgerVocabularyProvider(_type));
    final result = await showDialog<_NewPartyDetails>(
      context: context,
      builder: (context) => _AddPartyDialog(vocab: vocab),
    );
    if (result == null) return;
    await ref.read(ledgerControllerProvider).addParty(
          type: _type,
          name: result.name,
          phone: result.phone,
          address: result.address,
        );
  }
}

/// What [_AddPartyDialog] hands back - a name plus the two optional contact
/// fields from `docs/ledger-ui-improvements.md` #1. Applies to both
/// suppliers and customers (the doc's recommendation: building this once for
/// both costs nothing extra over restricting it to suppliers only, since
/// it's the same dialog and the same `LedgerParty` fields either way).
typedef _NewPartyDetails = ({String name, String? phone, String? address});

/// The add-party dialog's content (name, phone, address), as its own
/// [StatefulWidget] so its [TextEditingController]s are disposed by the
/// framework itself - only once this subtree is actually removed from the
/// tree, which is after the dialog's exit transition finishes.
///
/// Disposing the controller manually in the calling function, right after
/// `showDialog` resolves, used to race that same transition: `showDialog`'s
/// future completes as soon as the route is popped, not once its
/// still-playing exit animation finishes, so a still-visible
/// `AnimatedBuilder` frame could rebuild this dialog's `TextField` against a
/// controller that was just disposed out from under it - a
/// "TextEditingController was used after being disposed" assertion severe
/// enough to crash the whole app, not just this dialog.
class _AddPartyDialog extends StatefulWidget {
  const _AddPartyDialog({required this.vocab});

  final LedgerVocabulary vocab;

  @override
  State<_AddPartyDialog> createState() => _AddPartyDialogState();
}

class _AddPartyDialogState extends State<_AddPartyDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop((
      name: _name.text.trim(),
      phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      address: _address.text.trim().isEmpty ? null : _address.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add ${widget.vocab.partyNoun}'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: '${widget.vocab.partyNounCapital} name',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter a name' : null,
              ),
              const SizedBox(height: 12),
              // Same field style as `Worker.phone` on `worker_form_screen.dart`
              // - optional, Indian-mobile-shaped when something is typed, but
              // never required - see docs/ledger-ui-improvements.md #1.
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: const InputDecoration(
                  labelText: 'Phone (optional)',
                  prefixText: '+91 ',
                ),
                validator: (v) {
                  final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                  if (digits.isEmpty) return null;
                  if (digits.length != 10) {
                    return 'An Indian mobile number has 10 digits';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                textCapitalization: TextCapitalization.sentences,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Address (optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}

/// The dashboard hero banner from the approved design - "Total receivable"
/// above the customer list, "Total payable" above the supplier list - summed
/// across every account of that type, including voided entries' absence and
/// credit notes, because it is read straight off each party's own
/// [LedgerParty.balance] cache, which already excludes the one and includes
/// the other.
class _TotalBanner extends StatelessWidget {
  const _TotalBanner({required this.type, required this.vocab, required this.symbol});

  final LedgerPartyType type;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final parties = ref.watch(ledgerPartiesProvider(type)).valueOrNull ??
            const <LedgerParty>[];
        // A supplier's negative balance is what the business owes; a
        // customer's positive balance is what they owe - either way, the
        // headline figure is "money not yet settled", so this takes the
        // absolute value of each account rather than letting them cancel out
        // across different parties.
        final total =
            parties.fold(0.0, (sum, p) => sum + p.balance.abs());
        final scheme = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                vocab.totalLabel,
                style: text.labelLarge?.copyWith(color: scheme.onPrimaryContainer),
              ),
              const SizedBox(height: 2),
              Text(
                Fmt.money(total, symbol),
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimaryContainer,
                  fontFamily: 'IBM Plex Mono',
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '${parties.length} ${parties.length == 1 ? vocab.partyNoun : '${vocab.partyNoun}s'}',
                style: text.bodySmall?.copyWith(color: scheme.onPrimaryContainer),
              ),
            ],
          ),
        );
      },
    );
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
      // A worker's advance account opens straight into the statement - there
      // is nothing to bill a worker for. A supplier or customer opens the
      // three-tab Bills/Payments/Ledger container instead.
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => vocab.isWorker
              ? LedgerScreen(partyId: party.id, partyType: party.partyType)
              : PartyDetailScreen(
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
