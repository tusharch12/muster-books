import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/bill_line_item.dart';
import '../../models/ledger.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';

/// Raise a sales bill on a customer, or record a purchase bill from a
/// supplier - one full-screen form either way, matching the approved design:
/// itemised line items with a live subtotal, an optional flat-rupee
/// discount, a visually separate GST reference card that never touches the
/// total, and a confirm dialog before posting.
///
/// [partyId] is pre-filled and locked (with a "Change" affordance) when this
/// is opened from inside a party's Bills tab - the normal path. When it is
/// null, the party has to be picked (or added) before anything else can be
/// filled in - the path the "New bill" shortcut on a normal user's Bills
/// destination uses (see `app_shell.dart`'s nav decision), where speed
/// matters more than having already drilled into one party.
class CreateBillScreen extends ConsumerStatefulWidget {
  const CreateBillScreen({
    this.partyId,
    this.partyType = LedgerPartyType.customer,
    super.key,
  });

  final String? partyId;
  final LedgerPartyType partyType;

  @override
  ConsumerState<CreateBillScreen> createState() => _CreateBillScreenState();
}

class _LineItemRow {
  _LineItemRow({String description = '', double? quantity, double? rate})
      : description = TextEditingController(text: description),
        quantity = TextEditingController(
          text: quantity == null ? '' : Fmt.days(quantity),
        ),
        rate = TextEditingController(text: rate?.toStringAsFixed(0) ?? '');

  final TextEditingController description;
  final TextEditingController quantity;
  final TextEditingController rate;

  double get amount =>
      (double.tryParse(quantity.text.trim()) ?? 0) *
      (double.tryParse(rate.text.trim()) ?? 0);

  void dispose() {
    description.dispose();
    quantity.dispose();
    rate.dispose();
  }
}

class _CreateBillScreenState extends ConsumerState<CreateBillScreen> {
  final _formKey = GlobalKey<FormState>();
  final _discount = TextEditingController();
  final _gstin = TextEditingController();
  final _taxAmount = TextEditingController();
  final _note = TextEditingController();
  final _lines = <_LineItemRow>[_LineItemRow()];

  String? _partyId;
  DateTime _date = dateOnly(DateTime.now());
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _partyId = widget.partyId;
  }

  @override
  void dispose() {
    _discount.dispose();
    _gstin.dispose();
    _taxAmount.dispose();
    _note.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  double get _subtotal => _lines.fold(0.0, (sum, l) => sum + l.amount);

  double get _discountValue => double.tryParse(_discount.text.trim()) ?? 0;

  double get _total => (_subtotal - _discountValue).clamp(0, double.infinity);

  @override
  Widget build(BuildContext context) {
    final vocab = ref.watch(ledgerVocabularyProvider(widget.partyType));
    final symbol = ref.watch(currencySymbolProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final party = _partyId == null ? null : ref.watch(ledgerPartyProvider(_partyId!));

    return Scaffold(
      appBar: AppBar(title: Text('New ${vocab.billLabel.toLowerCase()}')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
          children: [
            _PartyCard(
              party: party,
              vocab: vocab,
              onChange: () => _pickParty(vocab),
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: const Text('Date'),
              subtitle: Text(Fmt.dayFull.format(_date)),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: () async {
                final today = dateOnly(DateTime.now());
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(today.year - 3),
                  lastDate: today,
                );
                if (picked != null) setState(() => _date = dateOnly(picked));
              },
            ),
            const SizedBox(height: 10),
            Text('Line items', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (var i = 0; i < _lines.length; i++)
              _LineItemCard(
                key: ValueKey(_lines[i]),
                row: _lines[i],
                symbol: symbol,
                onChanged: () => setState(() {}),
                onRemove: _lines.length > 1
                    ? () => setState(() {
                          _lines[i].dispose();
                          _lines.removeAt(i);
                        })
                    : null,
              ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _lines.add(_LineItemRow())),
              icon: const Icon(Icons.add),
              label: const Text('Add line'),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                labelText: 'Discount (optional)',
                prefixText: '$symbol ',
                helperText: 'A flat amount off the subtotal - never a percentage',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 18),
            _GstReferenceCard(gstin: _gstin, taxAmount: _taxAmount),
            const SizedBox(height: 18),
            TextFormField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'What is this bill for?',
              ),
            ),
            const SizedBox(height: 20),
            Card(
              color: scheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TotalRow(label: 'Subtotal', value: Fmt.money(_subtotal, symbol)),
                    if (_discountValue > 0)
                      _TotalRow(
                        label: 'Discount',
                        value: '- ${Fmt.money(_discountValue, symbol)}',
                      ),
                    const Divider(height: 18),
                    _TotalRow(
                      label: 'Total',
                      value: Fmt.money(_total, symbol),
                      emphasis: true,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: FilledButton.icon(
            onPressed: _saving ? null : () => _confirmAndPost(vocab, symbol),
            icon: const Icon(Icons.check),
            label: Text('Post ${vocab.billLabel.toLowerCase()}'),
          ),
        ),
      ),
    );
  }

  Future<void> _pickParty(LedgerVocabulary vocab) async {
    final partiesAsync = ref.read(ledgerPartiesProvider(widget.partyType));
    final parties = partiesAsync.valueOrNull ?? const <LedgerParty>[];
    final addController = TextEditingController();

    final pickedId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose a ${vocab.partyNoun}',
              style: Theme.of(sheetContext)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (parties.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('No ${vocab.partyNoun}s yet - add one below.'),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: parties.length,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(parties[i].name),
                    onTap: () => Navigator.of(sheetContext).pop(parties[i].id),
                  ),
                ),
              ),
            const Divider(height: 24),
            TextField(
              controller: addController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'New ${vocab.partyNoun} name',
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () =>
                  Navigator.of(sheetContext).pop('_new_:${addController.text.trim()}'),
              child: const Text('Add and use this one'),
            ),
          ],
        ),
      ),
    );
    addController.dispose();
    if (pickedId == null) return;

    if (pickedId.startsWith('_new_:')) {
      final name = pickedId.substring('_new_:'.length);
      if (name.isEmpty) return;
      final id = await ref.read(ledgerControllerProvider).addParty(
            type: widget.partyType,
            name: name,
          );
      setState(() => _partyId = id);
      return;
    }
    setState(() => _partyId = pickedId);
  }

  Future<void> _confirmAndPost(LedgerVocabulary vocab, String symbol) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final partyId = _partyId;
    if (partyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Choose a ${vocab.partyNoun} first')),
      );
      return;
    }
    if (_lines.every((l) => l.amount <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one line item')),
      );
      return;
    }

    final party = ref.read(ledgerPartyProvider(partyId));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Post this ${vocab.billLabel.toLowerCase()}?'),
        content: Text(
          '${Fmt.money(_total, symbol)} will be posted to '
          '${party?.name ?? 'this account'} right now - there is no draft '
          'stage. Once posted, it can only be reversed by an admin voiding '
          'it; it cannot be edited or deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Post now'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      final lineItems = [
        for (final l in _lines)
          if (l.amount > 0)
            BillLineItem(
              description: l.description.text.trim().isEmpty
                  ? 'Item'
                  : l.description.text.trim(),
              quantity: double.tryParse(l.quantity.text.trim()) ?? 1,
              rate: double.tryParse(l.rate.text.trim()) ?? 0,
            ),
      ];
      final by = ref.read(actorProvider);
      await ref.read(billControllerProvider).createBill(
            partyId: partyId,
            date: _date,
            lineItems: lineItems,
            discount: _discountValue > 0 ? _discountValue : null,
            gstin: _gstin.text.trim().isEmpty ? null : _gstin.text.trim(),
            taxAmount: double.tryParse(_taxAmount.text.trim()),
            note: _note.text,
            createdBy: by,
          );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _PartyCard extends StatelessWidget {
  const _PartyCard({required this.party, required this.vocab, required this.onChange});

  final LedgerParty? party;
  final LedgerVocabulary vocab;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          child: const Icon(Icons.storefront_outlined),
        ),
        title: Text(
          party?.name ?? 'No ${vocab.partyNoun} chosen',
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(vocab.partyNounCapital),
        trailing: TextButton(onPressed: onChange, child: const Text('Change')),
      ),
    );
  }
}

class _LineItemCard extends StatelessWidget {
  const _LineItemCard({
    required this.row,
    required this.symbol,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final _LineItemRow row;
  final String symbol;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: row.description,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Description'),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'What was sold or billed?'
                        : null,
                    onChanged: (_) => onChanged(),
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    tooltip: 'Remove line',
                    icon: const Icon(Icons.close),
                    onPressed: onRemove,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: row.quantity,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: const InputDecoration(labelText: 'Qty'),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: row.rate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: InputDecoration(labelText: 'Rate', prefixText: '$symbol '),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      Fmt.money(row.amount, symbol),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontFamily: 'IBM Plex Mono',
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Visually separate on purpose - a different fill from the rest of the
/// form - so it reads as "reference, not part of the money above" the
/// instant it is seen, matching §2.3 of `docs/billing-requirements.md`: GST
/// is recorded, never computed, and never folded into the total.
class _GstReferenceCard extends StatelessWidget {
  const _GstReferenceCard({required this.gstin, required this.taxAmount});

  final TextEditingController gstin;
  final TextEditingController taxAmount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.tertiary.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 18, color: scheme.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'GST reference - optional, not included in the total',
                  style: text.labelLarge?.copyWith(
                    color: scheme.tertiary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: gstin,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'GSTIN (optional)'),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: taxAmount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: const InputDecoration(labelText: 'Tax amount (optional)'),
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.label, required this.value, this.emphasis = false});

  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontWeight: emphasis ? FontWeight.w800 : FontWeight.w500,
      fontSize: emphasis ? 20 : 15,
      color: scheme.onSecondaryContainer,
      fontFamily: 'IBM Plex Mono',
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: style.copyWith(
                fontFamily: null,
                fontFeatures: null,
              ),
            ),
          ),
          Text(value, style: style),
        ],
      ),
    );
  }
}
