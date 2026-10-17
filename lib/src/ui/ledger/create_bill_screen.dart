import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/discount.dart';
import '../../core/enums.dart';
import '../../models/bill.dart';
import '../../models/bill_line_item.dart';
import '../../models/ledger.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';

/// Raise a sales bill on a customer, or record a purchase bill from a
/// supplier - one full-screen form either way, matching the approved design:
/// itemised line items (each with its own optional discount), a bill-level
/// discount applied to their sum, a GST rate that is actually calculated
/// into the total, and a confirm dialog before posting.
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
    this.editing,
    super.key,
  });

  final String? partyId;
  final LedgerPartyType partyType;

  /// **Correction mode, purchase bills only.** When set, this screen is not
  /// raising a new bill but fixing a data-entry mistake on this one (wrong
  /// description, qty, rate - see the owner's own framing on
  /// `BillDetailScreen`'s "Edit" action). Every field below is pre-filled
  /// from it, and saving voids [editing] (reason auto-supplied, never typed
  /// by the admin - see `_confirmAndPost`) and posts a fresh [Bill] with the
  /// corrected values in its place, rather than calling `createBill` alone.
  /// There is deliberately no in-place edit: the ledger's "never changes
  /// once posted" rule (see `BillRepository.voidBill`'s doc comment) applies
  /// here exactly as it does everywhere else; this screen just makes the
  /// void-then-recreate read as one action to the admin.
  final Bill? editing;

  @override
  ConsumerState<CreateBillScreen> createState() => _CreateBillScreenState();
}

/// `18` for a whole rate, `18.5` for a fractional one - no trailing zero.
/// Shared by every discount/GST label on this screen.
String _fmtPercent(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

/// A percentage discount or GST rate over 100% is always a typo, not a
/// legitimate rate - everything else about a discount's size (a flat amount
/// bigger than what it is applied against) is left to the repository's
/// negative-total guard, same as before.
String? _percentValidator(DiscountType type, String? raw) {
  if (type != DiscountType.percent) return null;
  final value = double.tryParse((raw ?? '').trim());
  if (value != null && value > 100) return 'Cannot exceed 100%';
  return null;
}

class _LineItemRow {
  _LineItemRow({
    String description = '',
    double? quantity,
    double? rate,
    Discount? discount,
  }) : description = TextEditingController(text: description),
       quantity = TextEditingController(
         text: quantity == null ? '' : Fmt.days(quantity),
       ),
       rate = TextEditingController(text: rate?.toStringAsFixed(0) ?? ''),
       discountValue = TextEditingController(
         text: discount == null ? '' : _fmtPercent(discount.value),
       ),
       discountEnabled = discount != null,
       discountType = discount?.type ?? DiscountType.flat;

  final TextEditingController description;
  final TextEditingController quantity;
  final TextEditingController rate;
  final TextEditingController discountValue;

  /// Collapsed by default - see the class doc comment on [CreateBillScreen]:
  /// most lines never need their own discount, so the field for one is
  /// hidden until a "+ Add discount" affordance reveals it. Starts open,
  /// pre-set from [discount], when this row was built from an existing
  /// line's data (see [CreateBillScreen.editing]).
  bool discountEnabled;
  DiscountType discountType;

  double get grossAmount =>
      (double.tryParse(quantity.text.trim()) ?? 0) *
      (double.tryParse(rate.text.trim()) ?? 0);

  /// This line's own discount, or `null` if it has none - either because
  /// the "+ Add discount" affordance was never used, or because it was used
  /// but no value was typed yet.
  Discount? get discount {
    if (!discountEnabled) return null;
    final value = double.tryParse(discountValue.text.trim()) ?? 0;
    if (value <= 0) return null;
    return Discount(type: discountType, value: value);
  }

  double get netAmount => grossAmount - (discount?.amountOff(grossAmount) ?? 0);

  void dispose() {
    description.dispose();
    quantity.dispose();
    rate.dispose();
    discountValue.dispose();
  }
}

class _CreateBillScreenState extends ConsumerState<CreateBillScreen> {
  final _formKey = GlobalKey<FormState>();
  final _gstin = TextEditingController();
  final _gstPercent = TextEditingController();
  final _externalReference = TextEditingController();
  final _note = TextEditingController();
  final _lines = <_LineItemRow>[_LineItemRow()];

  /// A walk-in sale: billed and paid in full on the spot, with no
  /// [LedgerParty] account behind it at all - see `Bill.isWalkIn`'s doc
  /// comment. Only ever offered when [_showWalkInToggle] holds; false
  /// everywhere else, including every purchase-bill screen, where a walk-in
  /// has no meaning (see that getter's doc comment).
  bool _isWalkIn = false;
  final _customerName = TextEditingController();
  final _customerPhone = TextEditingController();

  /// Same progressive-disclosure shape as a line's own discount, one level
  /// up - see [_LineItemRow.discountEnabled].
  bool _billDiscountEnabled = false;
  DiscountType _billDiscountType = DiscountType.flat;
  final _billDiscountValue = TextEditingController();

  String? _partyId;
  DateTime _date = dateOnly(DateTime.now());
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _partyId = widget.partyId;
    final editing = widget.editing;
    if (editing != null) _prefillFrom(editing);
  }

  /// Correction mode's setup - see [CreateBillScreen.editing]. Every
  /// controller and flag this screen reads from gets the existing bill's
  /// current value, so the admin lands on what looks like that same bill,
  /// just editable, rather than a blank form they have to redo from memory.
  void _prefillFrom(Bill editing) {
    _date = editing.date;
    _gstin.text = editing.gstin ?? '';
    _gstPercent.text = editing.gstPercent == null
        ? ''
        : _fmtPercent(editing.gstPercent!);
    _externalReference.text = editing.externalReference ?? '';
    _note.text = editing.note ?? '';

    final discount = editing.discount;
    _billDiscountEnabled = discount != null;
    _billDiscountType = discount?.type ?? DiscountType.flat;
    _billDiscountValue.text = discount == null
        ? ''
        : _fmtPercent(discount.value);

    // The default single empty row from the field initializer above is not
    // wanted once there is a real bill's lines to show instead.
    for (final line in _lines) {
      line.dispose();
    }
    _lines
      ..clear()
      ..addAll([
        for (final line in editing.lineItems)
          _LineItemRow(
            description: line.description,
            quantity: line.quantity,
            rate: line.rate,
            discount: line.discount,
          ),
      ]);
  }

  @override
  void dispose() {
    _gstin.dispose();
    _gstPercent.dispose();
    _externalReference.dispose();
    _note.dispose();
    _billDiscountValue.dispose();
    _customerName.dispose();
    _customerPhone.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  /// The toggle only makes sense where this screen's whole job is still
  /// "pick or add a customer" - once a specific party is already locked in
  /// (opened from inside that party's own Bills tab), billing *that*
  /// customer is unambiguous and a walk-in option would just be confusing.
  /// Customer-direction only: a purchase bill always needs a real supplier
  /// account to reconcile against, so there is no walk-in reading of one -
  /// see `Bill.isWalkIn`'s doc comment.
  bool get _showWalkInToggle =>
      widget.partyId == null && widget.partyType == LedgerPartyType.customer;

  /// Sum of every line's [_LineItemRow.netAmount] - i.e. after each line's
  /// own discount, but before the bill-level one. Mirrors `Bill.itemSubtotal`
  /// exactly, so the screen's running total agrees with what the repository
  /// will actually compute once posted.
  double get _itemSubtotal => _lines.fold(0.0, (sum, l) => sum + l.netAmount);

  /// The bill-level discount, or `null` on the same "enabled but empty"
  /// terms as [_LineItemRow.discount].
  Discount? get _billDiscount {
    if (!_billDiscountEnabled) return null;
    final value = double.tryParse(_billDiscountValue.text.trim()) ?? 0;
    if (value <= 0) return null;
    return Discount(type: _billDiscountType, value: value);
  }

  double get _subtotalAfterDiscount =>
      _itemSubtotal - (_billDiscount?.amountOff(_itemSubtotal) ?? 0);

  double? get _gstPercentValue {
    final value = double.tryParse(_gstPercent.text.trim());
    return (value == null || value <= 0) ? null : value;
  }

  double get _taxAmount =>
      _subtotalAfterDiscount * (_gstPercentValue ?? 0) / 100;

  double get _total => _subtotalAfterDiscount + _taxAmount;

  @override
  Widget build(BuildContext context) {
    final vocab = ref.watch(ledgerVocabularyProvider(widget.partyType));
    final symbol = ref.watch(currencySymbolProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final party = _partyId == null
        ? null
        : ref.watch(ledgerPartyProvider(_partyId!));

    // Correction mode reads as its own, plainly-worded action - not a
    // "new" bill - so the admin is never confused about what is about to
    // happen: see [CreateBillScreen.editing]'s doc comment.
    final isEditing = widget.editing != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEditing
              ? 'Edit purchase bill'
              : 'New ${vocab.billLabel.toLowerCase()}',
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
          children: [
            if (_showWalkInToggle) ...[
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(vocab.partyNounCapital),
                  ),
                  const ButtonSegment(value: true, label: Text('Walk-in sale')),
                ],
                selected: {_isWalkIn},
                onSelectionChanged: (s) => setState(() => _isWalkIn = s.first),
              ),
              const SizedBox(height: 14),
            ],
            if (_isWalkIn) ...[
              TextFormField(
                controller: _customerName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Customer name'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter a customer name'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _customerPhone,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: const InputDecoration(
                  labelText: 'Phone (optional)',
                  prefixText: '+91 ',
                ),
              ),
            ] else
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
            // Only a purchase bill (recorded FROM a supplier) ever has
            // "someone else's number" to carry - a sales bill is issued BY
            // this business, so there is no such number to record. See
            // docs/ledger-ui-improvements.md #2 and `Bill.externalReference`'s
            // doc comment.
            if (widget.partyType == LedgerPartyType.supplier) ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: _externalReference,
                decoration: const InputDecoration(
                  labelText: "Supplier's bill number (optional)",
                  hintText: 'The number already printed on their invoice',
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Line items',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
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
            _BillDiscountCard(
              enabled: _billDiscountEnabled,
              type: _billDiscountType,
              controller: _billDiscountValue,
              symbol: symbol,
              onToggle: (v) => setState(() {
                _billDiscountEnabled = v;
                if (!v) _billDiscountValue.clear();
              }),
              onTypeChanged: (t) => setState(() => _billDiscountType = t),
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 18),
            _GstReferenceCard(gstin: _gstin, gstPercent: _gstPercent),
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
                    _TotalRow(
                      label: 'Item subtotal',
                      value: Fmt.money(_itemSubtotal, symbol),
                    ),
                    if (_billDiscount case final d?) ...[
                      _TotalRow(
                        label:
                            'Bill discount'
                            '${d.type == DiscountType.percent ? ' (${_fmtPercent(d.value)}%)' : ''}',
                        value:
                            '- ${Fmt.money(d.amountOff(_itemSubtotal), symbol)}',
                      ),
                      _TotalRow(
                        label: 'Subtotal after discount',
                        value: Fmt.money(_subtotalAfterDiscount, symbol),
                      ),
                    ],
                    if (_gstPercentValue case final g?)
                      _TotalRow(
                        label: 'GST (${_fmtPercent(g)}%)',
                        value: '+ ${Fmt.money(_taxAmount, symbol)}',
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
            label: Text(
              isEditing
                  ? 'Save corrected bill'
                  : 'Post ${vocab.billLabel.toLowerCase()}',
            ),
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
              style: Theme.of(
                sheetContext,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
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
              onPressed: () => Navigator.of(
                sheetContext,
              ).pop('_new_:${addController.text.trim()}'),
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
      final id = await ref
          .read(ledgerControllerProvider)
          .addParty(type: widget.partyType, name: name);
      setState(() => _partyId = id);
      return;
    }
    setState(() => _partyId = pickedId);
  }

  Future<void> _confirmAndPost(LedgerVocabulary vocab, String symbol) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final partyId = _isWalkIn ? null : _partyId;
    if (!_isWalkIn && partyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Choose a ${vocab.partyNoun} first')),
      );
      return;
    }
    if (_lines.every((l) => l.grossAmount <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one line item')),
      );
      return;
    }

    final party = partyId == null
        ? null
        : ref.read(ledgerPartyProvider(partyId));
    final billedTo = _isWalkIn ? _customerName.text.trim() : party?.name;
    final editing = widget.editing;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          editing != null
              ? 'Save this correction?'
              : 'Post this ${vocab.billLabel.toLowerCase()}?',
        ),
        content: Text(
          editing != null
              ? 'Bill #${editing.billNumber} will be voided and replaced '
                    'with this corrected version, posting '
                    '${Fmt.money(_total, symbol)} to '
                    '${billedTo?.isNotEmpty == true ? billedTo : 'this account'}. '
                    'This cannot be undone.'
              : '${Fmt.money(_total, symbol)} will be posted to '
                    '${billedTo?.isNotEmpty == true ? billedTo : 'this account'} right '
                    'now - there is no draft stage. Once posted, it can only be '
                    'reversed by an admin voiding it; it cannot be edited or deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(editing != null ? 'Save now' : 'Post now'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      final lineItems = [
        for (final l in _lines)
          if (l.grossAmount > 0)
            BillLineItem(
              description: l.description.text.trim().isEmpty
                  ? 'Item'
                  : l.description.text.trim(),
              quantity: double.tryParse(l.quantity.text.trim()) ?? 1,
              rate: double.tryParse(l.rate.text.trim()) ?? 0,
              discount: l.discount,
            ),
      ];
      final by = ref.read(actorProvider);
      final billController = ref.read(billControllerProvider);

      // Correction mode: void the mistaken bill first, using the same
      // tested machinery as the manual void action, with a reason supplied
      // automatically - typing one for every typo-fix would add friction to
      // a flow whose entire point is to be low-friction (see
      // [CreateBillScreen.editing]'s doc comment). Only once that succeeds
      // does the corrected replacement get posted below; if it throws, the
      // catch blocks below fire and the create call never runs, so a failed
      // void never leaves two live bills behind.
      if (editing != null) {
        await billController.voidBill(
          editing.id,
          by: by,
          reason: 'Edited by $by - replaced with a corrected entry.',
        );
      }

      await billController.createBill(
        partyId: partyId,
        customerName: _isWalkIn ? _customerName.text : null,
        customerPhone: _isWalkIn ? _customerPhone.text : null,
        date: _date,
        lineItems: lineItems,
        discount: _billDiscount,
        gstin: _gstin.text.trim().isEmpty ? null : _gstin.text.trim(),
        gstPercent: _gstPercentValue,
        externalReference: widget.partyType == LedgerPartyType.supplier
            ? _externalReference.text
            : null,
        note: _note.text,
        createdBy: by,
      );
      if (mounted) {
        final navigator = Navigator.of(context);
        navigator.pop();
        // Also pop the old bill's own detail screen beneath this one - it
        // now shows voided, so there is nothing left there worth returning
        // to; this lands the admin back on the Bills list instead, same as
        // the normal create flow's single pop does when there is no such
        // screen underneath to skip.
        if (editing != null) navigator.pop();
      }
    } on StateError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not post this bill. $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _PartyCard extends StatelessWidget {
  const _PartyCard({
    required this.party,
    required this.vocab,
    required this.onChange,
  });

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
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: row.quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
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
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: InputDecoration(
                      labelText: 'Rate',
                      prefixText: '$symbol ',
                    ),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (row.discount != null)
                          Text(
                            Fmt.money(row.grossAmount, symbol),
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              decoration: TextDecoration.lineThrough,
                              fontFamily: 'IBM Plex Mono',
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        Text(
                          Fmt.money(row.netAmount, symbol),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFamily: 'IBM Plex Mono',
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (!row.discountEnabled)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    row.discountEnabled = true;
                    onChanged();
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add discount'),
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SegmentedButton<DiscountType>(
                    segments: const [
                      ButtonSegment(
                        value: DiscountType.flat,
                        label: Text('Flat'),
                      ),
                      ButtonSegment(
                        value: DiscountType.percent,
                        label: Text('%'),
                      ),
                    ],
                    selected: {row.discountType},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) {
                      row.discountType = s.first;
                      onChanged();
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: row.discountValue,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Discount',
                        isDense: true,
                        prefixText: row.discountType == DiscountType.flat
                            ? '$symbol '
                            : null,
                        suffixText: row.discountType == DiscountType.percent
                            ? '%'
                            : null,
                      ),
                      validator: (v) => _percentValidator(row.discountType, v),
                      onChanged: (_) => onChanged(),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove discount',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      row.discountEnabled = false;
                      row.discountValue.clear();
                      onChanged();
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The bill-level discount - a second, separate discount from any per-line
/// one, applied once to the sum of already item-discounted lines (see
/// `Bill`'s class doc comment for the exact order). Deliberately its own
/// card, visually distinct from both the line-item rows above and the GST
/// card below, so which figure it acts on is never ambiguous.
class _BillDiscountCard extends StatelessWidget {
  const _BillDiscountCard({
    required this.enabled,
    required this.type,
    required this.controller,
    required this.symbol,
    required this.onToggle,
    required this.onTypeChanged,
    required this.onChanged,
  });

  final bool enabled;
  final DiscountType type;
  final TextEditingController controller;
  final String symbol;
  final ValueChanged<bool> onToggle;
  final ValueChanged<DiscountType> onTypeChanged;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.local_offer_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Bill discount - off the line items\' total, optional',
                  style: text.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Switch(value: enabled, onChanged: onToggle),
            ],
          ),
          if (enabled) ...[
            const SizedBox(height: 10),
            SegmentedButton<DiscountType>(
              segments: const [
                ButtonSegment(
                  value: DiscountType.flat,
                  label: Text('Flat amount'),
                ),
                ButtonSegment(
                  value: DiscountType.percent,
                  label: Text('Percentage'),
                ),
              ],
              selected: {type},
              showSelectedIcon: false,
              onSelectionChanged: (s) => onTypeChanged(s.first),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: InputDecoration(
                labelText: 'Discount',
                prefixText: type == DiscountType.flat ? '$symbol ' : null,
                suffixText: type == DiscountType.percent ? '%' : null,
              ),
              validator: (v) => _percentValidator(type, v),
              onChanged: (_) => onChanged(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Visually separate on purpose - a different fill from the rest of the
/// form - so it reads as its own stage of the bill the instant it is seen.
/// GSTIN stays a free reference string with no arithmetic of its own; the
/// GST % below it is the one real input GST is calculated from, and that
/// calculation now IS part of the total shown further down this screen.
class _GstReferenceCard extends StatelessWidget {
  const _GstReferenceCard({required this.gstin, required this.gstPercent});

  final TextEditingController gstin;
  final TextEditingController gstPercent;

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
                  'GST - the rate below is calculated into the total',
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
            decoration: const InputDecoration(
              labelText: 'GSTIN (optional)',
              helperText: 'Reference only - not used in any calculation',
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: gstPercent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            decoration: const InputDecoration(
              labelText: 'GST % (optional)',
              suffixText: '%',
              helperText: 'Applied to the subtotal after the bill discount',
            ),
            validator: (v) => _percentValidator(DiscountType.percent, v),
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    this.emphasis = false,
  });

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
              style: style.copyWith(fontFamily: null, fontFeatures: null),
            ),
          ),
          Text(value, style: style),
        ],
      ),
    );
  }
}
