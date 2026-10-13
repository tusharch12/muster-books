import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/ledger.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import 'bills_tab.dart';
import 'ledger_screen.dart';
import 'payments_tab.dart';

/// A customer or supplier account in full: the bills raised against it, the
/// payments recorded on it, and the merged running ledger both post to - as
/// three tabs over one party, with the Billed/Received/Due strip from the
/// approved design staying visible underneath the tab bar no matter which
/// tab is open.
///
/// Workers do not get this screen. A worker's advance account is still
/// opened straight into [LedgerScreen] - there is no separate "bills" or
/// "payments" concept for a worker, so a three-tab container would be three
/// tabs with one of them always empty. [LedgerAccountsScreen] decides which
/// of the two this leads to, per party type.
class PartyDetailScreen extends ConsumerStatefulWidget {
  const PartyDetailScreen({
    required this.partyId,
    required this.partyType,
    super.key,
  });

  final String partyId;
  final LedgerPartyType partyType;

  @override
  ConsumerState<PartyDetailScreen> createState() => _PartyDetailScreenState();
}

class _PartyDetailScreenState extends ConsumerState<PartyDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vocab = ref.watch(ledgerVocabularyProvider(widget.partyType));
    final party = ref.watch(ledgerPartyProvider(widget.partyId));
    final statement = ref.watch(statementProvider(widget.partyId));
    final symbol = ref.watch(currencySymbolProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(party?.name ?? vocab.partyNounCapital),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            const Tab(text: 'Bills'),
            Tab(text: vocab.paymentsSectionLabel),
            const Tab(text: 'Ledger'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (party != null) _PartyContactInfo(party: party),
          _BilledReceivedDueStrip(statement: statement, vocab: vocab, symbol: symbol),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                BillsTab(partyId: widget.partyId, partyType: widget.partyType),
                PaymentsTab(partyId: widget.partyId, partyType: widget.partyType),
                LedgerStatementBody(
                  partyId: widget.partyId,
                  partyType: widget.partyType,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The strip the design keeps visible across every tab: what has been
/// billed, what has come back in (payments and credit notes together - both
/// reduce what is owed, the same way §2.5 of
/// `docs/billing-requirements.md` treats them), and the net figure due,
/// worded and coloured the same way [LedgerVocabulary.balanceLabel] already
/// does on the Ledger tab beneath it.
class _BilledReceivedDueStrip extends StatelessWidget {
  const _BilledReceivedDueStrip({
    required this.statement,
    required this.vocab,
    required this.symbol,
  });

  final Statement statement;
  final LedgerVocabulary vocab;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final billed = statement.lines
        .where((l) => l.entry.type == LedgerEntryType.bill && !l.entry.isVoided)
        .fold(0.0, (sum, l) => sum + l.entry.amount);
    final received = statement.lines
        .where(
          (l) =>
              (l.entry.type == LedgerEntryType.payment ||
                  l.entry.type == LedgerEntryType.credit) &&
              !l.entry.isVoided,
        )
        .fold(0.0, (sum, l) => sum + l.entry.amount);
    final due = statement.closingBalance;
    final settled = due.abs() < 0.5;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(child: _StripStat(label: 'Billed', value: Fmt.money(billed, symbol))),
          Expanded(
            child: _StripStat(
              label: vocab.paymentsSectionLabel,
              value: Fmt.money(received, symbol),
            ),
          ),
          Expanded(
            child: _StripStat(
              label: settled ? 'Settled' : vocab.totalLabel,
              value: Fmt.money(due.abs(), symbol),
              emphasis: true,
              valueColor:
                  settled ? null : (due > 0 ? scheme.error : scheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// The phone/address collected on the add-party dialog (see
/// `docs/ledger-ui-improvements.md` #1, acceptance criterion 1: "adding a
/// supplier with a phone number and an address, then reopening their
/// account, shows both back"). Renders nothing at all - not even an empty
/// row - when neither field is set, which is the common case for every
/// party added before this feature existed.
class _PartyContactInfo extends StatelessWidget {
  const _PartyContactInfo({required this.party});

  final LedgerParty party;

  @override
  Widget build(BuildContext context) {
    final phone = party.phone;
    final address = party.address;
    if ((phone == null || phone.isEmpty) && (address == null || address.isEmpty)) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (phone != null && phone.isNotEmpty)
            _ContactRow(icon: Icons.phone_outlined, text: '+91 $phone'),
          if (address != null && address.isNotEmpty) ...[
            if (phone != null && phone.isNotEmpty) const SizedBox(height: 4),
            _ContactRow(icon: Icons.location_on_outlined, text: address),
          ],
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _StripStat extends StatelessWidget {
  const _StripStat({
    required this.label,
    required this.value,
    this.valueColor,
    this.emphasis = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        Text(
          value,
          style: (emphasis ? text.titleMedium : text.titleSmall)?.copyWith(
            fontWeight: FontWeight.w700,
            color: valueColor,
            fontFamily: 'IBM Plex Mono',
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
